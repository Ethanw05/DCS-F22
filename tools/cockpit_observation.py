"""Operator IPC for read-only cockpit observation; pilot controls remain real UI clicks."""
from __future__ import annotations

import argparse
import json
import math
import os
from pathlib import Path
import re
import tempfile


DEFAULT_DIRECTORY = Path.home() / 'Saved Games/DCS/Scripts/F22ConvoyTest'
FIXTURES = ('air', 'ground', 'sea', 'navigation', 'emitters', 'missile')
ACTIONS = ('BEGIN', 'END', 'FIXTURE', 'SLOT', 'FINISH')
IDENTIFIER = re.compile(r'cockpit\.[A-Za-z0-9_.-]+\Z')
FIELD = re.compile(r'[A-Za-z0-9_]+\Z')


def read_text(path: Path, maximum: int = 4096) -> str:
    with path.open('rb') as stream:
        raw = stream.read(maximum + 1)
    if len(raw) > maximum or raw.startswith(b'\xef\xbb\xbf'):
        raise ValueError(f'oversized or BOM-prefixed observer file: {path.name}')
    return raw.decode('utf-8')


def one_line(text: str) -> str:
    value = text.removesuffix('\n').removesuffix('\r')
    if any(ord(char) < 32 or ord(char) == 127 for char in value):
        raise ValueError('observer protocol requires one plain line')
    return value


def sequence_number(text: str) -> int:
    if not re.fullmatch(r'[0-9]{1,5}', text) or int(text) > 10000:
        raise ValueError('observer sequence must be an integer from 0 to 10000')
    return int(text)


def acknowledgement(directory: Path) -> dict:
    cells = one_line(read_text(directory / 'cockpit-ack.txt')).split('|')
    if len(cells) < 3:
        raise ValueError('incomplete observer acknowledgement')
    sequence = sequence_number(cells[0])
    if sequence == 0 and cells[1] == 'READY' and len(cells) == 3 and cells[2]:
        return {'sequence': sequence, 'state': 'READY', 'session': cells[2]}
    if len(cells) != 4 or cells[1] != 'OK' or cells[2] not in ACTIONS:
        raise ValueError('invalid observer acknowledgement')
    stamp = float(cells[3])
    if not math.isfinite(stamp) or stamp < 0:
        raise ValueError('invalid acknowledgement clock')
    return {'sequence': sequence, 'state': 'OK', 'action': cells[2], 'time': stamp}


def validate_arguments(action: str, argument: str, reason: str) -> None:
    if action == 'BEGIN' and (len(argument) > 100 or not IDENTIFIER.fullmatch(argument)):
        raise ValueError('case ID must be cockpit.<name>, at most 100 characters')
    if action == 'END' and (argument not in ('PASS', 'FAIL', 'SKIP') or not reason.strip()):
        raise ValueError('END requires PASS/FAIL/SKIP and an explicit observation reason')
    if action == 'FIXTURE' and argument not in FIXTURES:
        raise ValueError('unknown scene fixture')
    if action == 'SLOT' and argument not in ('air', 'approach'):
        raise ValueError('unknown player slot')
    if action == 'FINISH' and argument:
        raise ValueError('FINISH accepts no argument')


def request_bytes(sequence: int, action: str, argument: str = '', reason: str = '') -> bytes:
    if not isinstance(sequence, int) or isinstance(sequence, bool) or not 1 <= sequence <= 10000:
        raise ValueError('request sequence exhausted or invalid')
    if action not in ACTIONS or any('|' in item or one_line(item) != item for item in (argument, reason)):
        raise ValueError('invalid observer action or delimiter in argument')
    if action != 'END' and reason:
        raise ValueError('only END accepts a reason')
    validate_arguments(action, argument, reason)
    suffix = '|' + reason if action == 'END' else ''
    encoded = f'{sequence}|{action}|{argument}{suffix}\n'.encode('utf-8')
    if len(encoded) > 1024:
        raise ValueError('observer request exceeds 1024 bytes')
    return encoded


def previous_request(directory: Path) -> tuple[int, str]:
    cells = one_line(read_text(directory / 'cockpit-request.txt', 1024)).split('|')
    if cells == ['0', 'IDLE', '']:
        return 0, 'IDLE'
    if len(cells) not in (3, 4):
        raise ValueError('invalid existing observer request')
    sequence = sequence_number(cells[0])
    request_bytes(sequence, cells[1], cells[2], cells[3] if len(cells) == 4 else '')
    return sequence, cells[1]


def atomic_request(path: Path, payload: bytes) -> None:
    temporary = None
    try:
        with tempfile.NamedTemporaryFile(prefix='.cockpit-request-', suffix='.tmp',
                                         dir=path.parent, delete=False) as stream:
            temporary = Path(stream.name)
            stream.write(payload)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    finally:
        if temporary is not None and temporary.exists():
            temporary.unlink()


def submit(directory: Path, action: str, argument: str = '', reason: str = '') -> dict:
    # Exclusive operator lock prevents two CLI processes from reusing the same ACK.
    lock = directory / '.cockpit-operator.lock'
    try:
        descriptor = os.open(lock, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    except FileExistsError as error:
        raise ValueError('another operator request is in progress; lock already exists') from error
    try:
        os.close(descriptor)
        ack = acknowledgement(directory)
        previous, previous_action = previous_request(directory)
        if previous != ack['sequence']:
            raise ValueError(f'unacknowledged or inconsistent request: request={previous}, ack={ack["sequence"]}')
        if previous and ack.get('action') != previous_action:
            raise ValueError('acknowledgement does not match the previous action')
        if previous_action == 'FINISH':
            raise ValueError('observer session is already finished')
        sequence = previous + 1
        payload = request_bytes(sequence, action, argument, reason)
        atomic_request(directory / 'cockpit-request.txt', payload)
        return {'state': 'SUBMITTED_NOT_ACKNOWLEDGED', 'sequence': sequence, 'action': action}
    finally:
        lock.unlink()


def read_sample(directory: Path) -> dict:
    sample = json.loads(read_text(directory / 'cockpit-latest.json', 2 * 1024 * 1024))
    if not isinstance(sample, dict) or len(sample) > 2048:
        raise ValueError('invalid latest sample')
    for name, value in sample.items():
        if not FIELD.fullmatch(name) or isinstance(value, bool) or not isinstance(value, (int, float, str)):
            raise ValueError('latest sample must contain typed flat observations')
        if isinstance(value, (int, float)) and not math.isfinite(value):
            raise ValueError('nonfinite latest observation')
    return sample


def latest(directory: Path, fields: str | None = None) -> dict:
    sample = read_sample(directory)
    if fields is None:
        return sample
    names = fields.split(',')
    if len(names) > 1024 or any(not FIELD.fullmatch(name) for name in names):
        raise ValueError('fields must be a comma-separated list of parameter names')
    names = list(dict.fromkeys(['time', 'case'] + names))
    return {'values': {name: sample[name] for name in names if name in sample},
            'missing': [name for name in names if name not in sample]}


def status(directory: Path) -> dict:
    result = {'ack': acknowledgement(directory)}
    cells = one_line(read_text(directory / 'cockpit-status.txt')).split('|')
    if len(cells) != 2 or (cells[1] != 'IDLE' and not IDENTIFIER.fullmatch(cells[1])):
        raise ValueError('invalid observer status')
    stamp = float(cells[0])
    if not math.isfinite(stamp) or stamp < 0:
        raise ValueError('invalid observer status clock')
    result.update(time=stamp, active=cells[1], request_sequence=previous_request(directory)[0])
    result['pending'] = result['request_sequence'] != result['ack']['sequence']
    return result


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(description=__doc__)
    result.add_argument('--directory', type=Path, default=DEFAULT_DIRECTORY)
    commands = result.add_subparsers(dest='command', required=True)
    commands.add_parser('status')
    commands.add_parser('latest').add_argument('--fields')
    commands.add_parser('begin').add_argument('identifier')
    end = commands.add_parser('end')
    end.add_argument('verdict', choices=('PASS', 'FAIL', 'SKIP'))
    end.add_argument('reason')
    commands.add_parser('fixture').add_argument('kind', choices=FIXTURES)
    commands.add_parser('slot').add_argument('phase', choices=('air', 'approach'))
    commands.add_parser('finish')
    return result


def main(argv=None) -> int:
    args = parser().parse_args(argv)
    try:
        if args.command == 'latest':
            value = latest(args.directory, args.fields)
        elif args.command == 'status':
            value = status(args.directory)
        else:
            argument = getattr(args, 'identifier', getattr(args, 'verdict',
                       getattr(args, 'kind', getattr(args, 'phase', ''))))
            value = submit(args.directory, args.command.upper(), argument, getattr(args, 'reason', ''))
        print(json.dumps(value, ensure_ascii=True, allow_nan=False))
        return 0
    except (OSError, ValueError) as error:
        print(json.dumps({'state': 'ERROR', 'reason': str(error)}))
        return 1


if __name__ == '__main__':
    raise SystemExit(main())
