"""Explicit navigation publication port for isolated weapon/ballistic owners."""
def navigation_packet(h, n=0, u=1000, e=0, valid=True):
    sequence = (h.get('F22_NAV_POSITION_SEQUENCE') or 0) + 2
    generation = h.get('EFM_PHYSICAL_GENERATION') or 3
    h.seed({'EFM_PHYSICAL_VALID': 1, 'EFM_PHYSICAL_GENERATION': generation,
            'F22_NAV_POSITION_SCHEMA': 1, 'F22_NAV_POSITION_SEQUENCE': sequence,
            'F22_NAV_POSITION_TIME': h.state.time, 'F22_NAV_POSITION_GENERATION': generation,
            'F22_NAV_POSITION_VALID': int(valid), 'F22_NAV_POSITION_N': n,
            'F22_NAV_POSITION_U': u, 'F22_NAV_POSITION_E': e})
