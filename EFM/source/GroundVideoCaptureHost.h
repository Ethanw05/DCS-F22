// GPL-3.0-or-later. Windows side of the opt-in ground-radar texture capture:
// staging copies of the game's own render targets through GroundVideoProbe's
// checked renderer access, and bounded file output. Read-only for the engine.
#pragma once
#include "GroundVideoCapture.h"
#include "GroundVideoProbe.h"
#include <new>
namespace GroundVideoCapture {
struct Target { const char *name,*target;unsigned layer; };
inline constexpr std::array<Target,4> targets{{
  {"RadarOrtho","RadarOrtho",0},{"RadarOrthoDepth","RadarOrthoDepth",0},
  {"RadarShadowmap0","RadarShadowmap",0},{"mfd8","mfd8",0}}};
struct Slot {
  TextureInfo info;
  std::vector<unsigned char> data;
  ID3D11Texture2D *staging{};
};
struct Gpu {
  std::mutex mutex;
  std::array<Slot,targets.size()> slots;
  bool copied{},finished{};
  unsigned attempts{};
};
inline Gpu gpu;
inline std::atomic<bool> job_pending{};
inline constexpr unsigned maximum_map_attempts = 600;
// Staging textures are created and released only by render-thread jobs.
inline void clear_locked(const char *status) {
  for (std::size_t i=0;i<gpu.slots.size();++i) {
    auto &slot=gpu.slots[i];
    if (slot.staging) {slot.staging->Release();slot.staging=nullptr;}
    slot.data.clear();slot.info={};
    slot.info.name=targets[i].name;slot.info.target=targets[i].target;slot.info.layer=targets[i].layer;
    slot.info.status=status;
  }
}
inline void refuse_locked(const std::string &status) {
  for (auto &slot : gpu.slots) {
    if (slot.staging) {slot.staging->Release();slot.staging=nullptr;}
    if (slot.info.status=="copied" || slot.info.status=="not_captured") slot.info.status=status;
  }
  gpu.finished=true;
}
// Render-thread job 1: one CopyResource per target into a fresh staging texture.
inline void copy_job() {
  std::lock_guard<std::mutex> hold(gpu.mutex);
  clear_locked("not_captured");
  gpu.copied=true;gpu.finished=false;gpu.attempts=0;
  GroundVideoProbe::Backend access;
  if (const int code=GroundVideoProbe::acquire(access)) {refuse_locked("backend_refused_"+std::to_string(code));return;}
  GroundVideoProbe::ContextLock context;
  if (!GroundVideoProbe::enter(access,context)) {refuse_locked("no_render_context");return;}
  GroundVideoProbe::list_resources(access);
  bool any=false;
  for (auto &slot : gpu.slots) {
    auto &info=slot.info;
    GroundVideoProbe::TextureRef reference;
    ID3D11Texture2D *texture{};
    const int code=GroundVideoProbe::open(access,info.target.c_str(),reference,texture);
    if (code==5) {info.status="missing";continue;}
    if (code || !texture) {info.status="not_texture2d";continue;}
    D3D11_TEXTURE2D_DESC d{};
    texture->GetDesc(&d);
    info.width=d.Width;info.height=d.Height;info.format=static_cast<unsigned>(d.Format);
    info.array_size=d.ArraySize;info.mip_levels=d.MipLevels;info.bytes_per_pixel=bytes_per_pixel(info.format);
    const char *why=refusal(d.Width,d.Height,info.format,d.SampleDesc.Count);
    if (!why && info.layer>=d.ArraySize) why="missing_layer";
    if (why) {info.status=why;texture->Release();continue;}
    d.Usage=D3D11_USAGE_STAGING;d.BindFlags=0;d.CPUAccessFlags=D3D11_CPU_ACCESS_READ;d.MiscFlags=0;
    if (FAILED(access.device->CreateTexture2D(&d,nullptr,&slot.staging)) || !slot.staging) {
      slot.staging=nullptr;info.status="staging_failed";texture->Release();continue;
    }
    access.context->CopyResource(slot.staging,texture);
    texture->Release();
    info.status="copied";any=true;
  }
  if (!any) gpu.finished=true;
}
// Render-thread job 2 (repeated): non-blocking Map of each staging copy.
inline void map_job() {
  std::lock_guard<std::mutex> hold(gpu.mutex);
  if (!gpu.copied || gpu.finished) return;
  GroundVideoProbe::Backend access;
  if (const int code=GroundVideoProbe::acquire(access)) {refuse_locked("backend_refused_"+std::to_string(code));return;}
  GroundVideoProbe::ContextLock context;
  if (!GroundVideoProbe::enter(access,context)) {refuse_locked("no_render_context");return;}
  ++gpu.attempts;
  bool waiting=false;
  for (auto &slot : gpu.slots) {
    if (!slot.staging) continue;
    auto &info=slot.info;
    const UINT subresource=D3D11CalcSubresource(0,info.layer,info.mip_levels);
    D3D11_MAPPED_SUBRESOURCE mapped{};
    const HRESULT hr=access.context->Map(slot.staging,subresource,D3D11_MAP_READ,D3D11_MAP_FLAG_DO_NOT_WAIT,&mapped);
    if (hr==DXGI_ERROR_WAS_STILL_DRAWING && gpu.attempts<maximum_map_attempts) {waiting=true;continue;}
    if (SUCCEEDED(hr)) {
      const std::size_t row=static_cast<std::size_t>(info.width)*info.bytes_per_pixel;
      if (mapped.pData && row && mapped.RowPitch>=row) {
        try {
          slot.data.resize(row*info.height);
          for (unsigned y=0;y<info.height;++y)
            std::memcpy(slot.data.data()+row*y,static_cast<const unsigned char *>(mapped.pData)+static_cast<std::size_t>(mapped.RowPitch)*y,row);
          info.bytes=slot.data.size();info.status="ok";
        } catch (const std::bad_alloc &) {slot.data.clear();info.status="out_of_memory";}
      } else info.status="bad_pitch";
      access.context->Unmap(slot.staging,subresource);
    } else info.status=hr==DXGI_ERROR_WAS_STILL_DRAWING?"map_timeout":"map_failed";
    slot.staging->Release();slot.staging=nullptr;
  }
  if (!waiting) gpu.finished=true;
}
inline void request_job(void (*job)()) {
  if (job_pending.exchange(true)) return;
  const std::function<void()> queued=[job]{job();job_pending=false;};
  if (const int code=GroundVideoProbe::enqueue(queued,"F22 ground-radar texture capture")) {
    job_pending=false;
    std::lock_guard<std::mutex> hold(gpu.mutex);
    gpu.copied=true;
    refuse_locked("queue_refused_"+std::to_string(code));
  }
}
// Called from the owned indicator's parameter callback only. request_copy
// starts one capture; request_progress queues whichever job is still due (the
// copy itself if an earlier job was outstanding, else the next Map attempt).
inline void request_progress() {
  bool copied{};
  {std::lock_guard<std::mutex> hold(gpu.mutex);if (gpu.copied && gpu.finished) return;copied=gpu.copied;}
  request_job(copied?&map_job:&copy_job);
}
inline void request_copy() {
  {std::lock_guard<std::mutex> hold(gpu.mutex);gpu.copied=false;gpu.finished=false;}
  request_progress();
}
inline bool finished() {
  std::lock_guard<std::mutex> hold(gpu.mutex);
  return gpu.copied && gpu.finished;
}
// Simulation thread: collect the results. Unfinished copies are reported with
// `pending_status`; their staging textures are released by the next copy job.
struct Dump { TextureInfo info;std::vector<unsigned char> data; };
inline std::vector<Dump> take(const char *pending_status) {
  std::vector<Dump> out;
  std::lock_guard<std::mutex> hold(gpu.mutex);
  for (std::size_t i=0;i<gpu.slots.size();++i) {
    auto &slot=gpu.slots[i];
    Dump dump{slot.info,std::move(slot.data)};
    slot.data.clear();
    dump.info.name=targets[i].name;dump.info.target=targets[i].target;dump.info.layer=targets[i].layer;
    if (dump.info.status!="ok") dump.data.clear();
    if (dump.info.status=="copied" || dump.info.status=="not_captured" || dump.info.status.empty())
      dump.info.status=pending_status;
    slot.info={};
    out.push_back(std::move(dump));
  }
  gpu.copied=false;gpu.finished=false;
  return out;
}

// File output. The folder is supplied by the cockpit (lfs.writedir()), UTF-8.
inline std::wstring widen(std::string_view utf8) {
  if (utf8.empty() || utf8.size()>1024) return {};
  const int length=MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,utf8.data(),static_cast<int>(utf8.size()),nullptr,0);
  if (length<=0) return {};
  std::wstring wide(static_cast<std::size_t>(length),L'\0');
  if (MultiByteToWideChar(CP_UTF8,MB_ERR_INVALID_CHARS,utf8.data(),static_cast<int>(utf8.size()),wide.data(),length)!=length) return {};
  return wide;
}
// Absolute drive or UNC path of a sane length, with a trailing separator.
inline std::wstring folder(std::string_view utf8) {
  auto wide=widen(utf8);
  if (wide.size()<3 || wide.size()>200) return {};
  const bool drive=wide[1]==L':' && (wide[2]==L'\\' || wide[2]==L'/');
  const bool network=wide[0]==L'\\' && wide[1]==L'\\';
  if (!drive && !network) return {};
  if (wide.back()!=L'\\' && wide.back()!=L'/') wide+=L'\\';
  return wide;
}
inline bool exists(const std::wstring &path) {
  return GetFileAttributesW(path.c_str())!=INVALID_FILE_ATTRIBUTES;
}
inline bool write_file(const std::wstring &path,const void *data,std::size_t size) {
  if (path.empty() || size>maximum_bytes) return false;
  const HANDLE file=CreateFileW(path.c_str(),GENERIC_WRITE,0,nullptr,CREATE_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);
  if (file==INVALID_HANDLE_VALUE) return false;
  DWORD written{};
  const bool ok=!size || (WriteFile(file,data,static_cast<DWORD>(size),&written,nullptr) && written==size);
  return CloseHandle(file) && ok;
}
// First unused cap_<NNN>.json index, or -1 when the folder is full.
inline int next_index(const std::wstring &directory,int from=0) {
  for (int index=from<0?0:from;index<=maximum_index;++index)
    if (!exists(directory+widen(file_name(index,{},"json")))) return index;
  return -1;
}
}
