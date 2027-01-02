#include "native_channel.h"

#include <flutter/standard_method_codec.h>
#include <knownfolders.h>
#include <mfapi.h>
#include <mfidl.h>
#include <mfreadwrite.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <wrl/client.h>

#include <thread>
#include <utility>
#include <vector>

#include "resource.h"

using flutter::EncodableMap;
using flutter::EncodableValue;
using Microsoft::WRL::ComPtr;

namespace {

constexpr wchar_t kKey[] = L"Software\\Sonora AI";

std::wstring Wide(const std::string& s) {
  const int n = ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), nullptr, 0);
  std::wstring w(n, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, s.data(), static_cast<int>(s.size()), w.data(), n);
  return w;
}

std::string Utf8(const wchar_t* w) {
  const int n = ::WideCharToMultiByte(CP_UTF8, 0, w, -1, nullptr, 0, nullptr, nullptr);
  if (n <= 1) return std::string();
  std::string s(n - 1, '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, w, -1, s.data(), n, nullptr, nullptr);
  return s;
}

std::wstring Text(const EncodableMap& args, const char* name) {
  const auto it = args.find(EncodableValue(name));
  if (it == args.end()) return std::wstring();
  const auto* s = std::get_if<std::string>(&it->second);
  return s ? Wide(*s) : std::wstring();
}

int Number(const EncodableMap& args, const char* name) {
  const auto it = args.find(EncodableValue(name));
  const auto* n = it == args.end() ? nullptr : std::get_if<int32_t>(&it->second);
  return n ? *n : -1;
}

int PhysicalCores() {
  DWORD size = 0;
  ::GetLogicalProcessorInformationEx(RelationProcessorCore, nullptr, &size);
  std::vector<char> data(size);
  auto* first = reinterpret_cast<SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX*>(data.data());
  if (size == 0 || !::GetLogicalProcessorInformationEx(RelationProcessorCore, first, &size)) return 1;
  // Em processadores com núcleos de desempenho e de economia, só os de desempenho ajudam no cálculo.
  BYTE best = 0;
  for (DWORD at = 0; at < size;) {
    auto* p = reinterpret_cast<SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX*>(data.data() + at);
    if (p->Processor.EfficiencyClass > best) best = p->Processor.EfficiencyClass;
    at += p->Size;
  }
  int cores = 0;
  for (DWORD at = 0; at < size;) {
    auto* p = reinterpret_cast<SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX*>(data.data() + at);
    if (p->Processor.EfficiencyClass == best) cores++;
    at += p->Size;
  }
  return cores < 1 ? 1 : cores;
}

EncodableMap DeviceInfo(const std::wstring& folder) {
  MEMORYSTATUSEX memory = {};
  memory.dwLength = sizeof(memory);
  ::GlobalMemoryStatusEx(&memory);
  ULARGE_INTEGER free = {};
  ::GetDiskFreeSpaceExW(folder.empty() ? nullptr : folder.c_str(), &free, nullptr, nullptr);
  wchar_t cpu[256] = {}, name[256] = {};
  DWORD size = sizeof(cpu);
  ::RegGetValueW(HKEY_LOCAL_MACHINE, L"HARDWARE\\DESCRIPTION\\System\\CentralProcessor\\0", L"ProcessorNameString", RRF_RT_REG_SZ, nullptr, cpu, &size);
  size = 256;
  ::GetComputerNameExW(ComputerNameDnsHostname, name, &size);
  return EncodableMap{
      {EncodableValue("name"), EncodableValue(Utf8(name))},
      {EncodableValue("cpu"), EncodableValue(Utf8(cpu))},
      {EncodableValue("ramMb"), EncodableValue(static_cast<int>(memory.ullTotalPhys / 1048576))},
      {EncodableValue("freeMb"), EncodableValue(static_cast<int>(free.QuadPart / 1048576))},
      {EncodableValue("fast"), EncodableValue(PhysicalCores())},
  };
}

// Escolher uma pasta ou onde salvar um arquivo. Vazio quando a pessoa cancela.
std::string Pick(HWND owner, bool folder, const std::wstring& title, const std::wstring& name, const std::wstring& ext) {
  ComPtr<IFileDialog> dialog;
  if (FAILED(::CoCreateInstance(folder ? CLSID_FileOpenDialog : CLSID_FileSaveDialog, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog)))) return std::string();
  DWORD options = 0;
  dialog->GetOptions(&options);
  dialog->SetOptions(options | FOS_FORCEFILESYSTEM | (folder ? FOS_PICKFOLDERS : FOS_OVERWRITEPROMPT));
  if (!title.empty()) dialog->SetTitle(title.c_str());
  const std::wstring pattern = L"*." + ext, label = L"Áudio " + ext;
  if (!folder) {
    COMDLG_FILTERSPEC filter = {label.c_str(), pattern.c_str()};
    dialog->SetFileTypes(1, &filter);
    dialog->SetDefaultExtension(ext.c_str());
    dialog->SetFileName(name.c_str());
  }
  if (FAILED(dialog->Show(owner))) return std::string();
  ComPtr<IShellItem> item;
  PWSTR path = nullptr;
  if (FAILED(dialog->GetResult(&item)) || FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &path))) return std::string();
  const std::string chosen = Utf8(path);
  ::CoTaskMemFree(path);
  return chosen;
}

// Energia média de cada 1024 amostras do MP3, para desenhar a onda da música.
// As bibliotecas são abertas aqui porque o Windows N não as tem; nele a lista volta vazia.
std::vector<double> ReadLevels(const std::wstring& path) {
  std::vector<double> out;
  const HMODULE plat = ::LoadLibraryExW(L"mfplat.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  const HMODULE reading = ::LoadLibraryExW(L"mfreadwrite.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  if (!plat || !reading) return out;
  const auto startup = reinterpret_cast<decltype(&::MFStartup)>(::GetProcAddress(plat, "MFStartup"));
  const auto shutdown = reinterpret_cast<decltype(&::MFShutdown)>(::GetProcAddress(plat, "MFShutdown"));
  const auto new_type = reinterpret_cast<decltype(&::MFCreateMediaType)>(::GetProcAddress(plat, "MFCreateMediaType"));
  const auto open = reinterpret_cast<decltype(&::MFCreateSourceReaderFromURL)>(::GetProcAddress(reading, "MFCreateSourceReaderFromURL"));
  if (!startup || !shutdown || !new_type || !open || FAILED(startup(MF_VERSION, MFSTARTUP_LITE))) return out;
  {
    const DWORD stream = static_cast<DWORD>(MF_SOURCE_READER_FIRST_AUDIO_STREAM);
    ComPtr<IMFSourceReader> reader;
    ComPtr<IMFMediaType> type, now;
    UINT32 channels = 0, bits = 0;
    if (SUCCEEDED(open(path.c_str(), nullptr, &reader)) && SUCCEEDED(new_type(&type)) && SUCCEEDED(type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Audio)) &&
        SUCCEEDED(type->SetGUID(MF_MT_SUBTYPE, MFAudioFormat_PCM)) && SUCCEEDED(reader->SetCurrentMediaType(stream, nullptr, type.Get())) &&
        SUCCEEDED(reader->GetCurrentMediaType(stream, &now)) && SUCCEEDED(now->GetUINT32(MF_MT_AUDIO_NUM_CHANNELS, &channels)) &&
        SUCCEEDED(now->GetUINT32(MF_MT_AUDIO_BITS_PER_SAMPLE, &bits)) && bits == 16 && channels > 0) {
      double sum = 0;
      UINT32 n = 0;
      for (;;) {
        DWORD flags = 0;
        ComPtr<IMFSample> sample;
        if (FAILED(reader->ReadSample(stream, 0, nullptr, &flags, nullptr, &sample)) || (flags & MF_SOURCE_READERF_ERROR)) {
          out.clear();
          break;
        }
        ComPtr<IMFMediaBuffer> buffer;
        BYTE* data = nullptr;
        DWORD size = 0;
        if (sample && SUCCEEDED(sample->ConvertToContiguousBuffer(&buffer)) && SUCCEEDED(buffer->Lock(&data, nullptr, &size))) {
          const auto* pcm = reinterpret_cast<const INT16*>(data);
          for (DWORD i = 0; i < size / 2; i++) {
            const double v = pcm[i] / 32768.0;
            sum += v * v;
            if (++n == 1024 * channels) {
              out.push_back(sum / n);
              sum = 0;
              n = 0;
            }
          }
          buffer->Unlock();
        }
        if (flags & MF_SOURCE_READERF_ENDOFSTREAM) break;
      }
    }
  }
  shutdown();
  return out;
}

struct LevelsWork {
  std::unique_ptr<flutter::MethodResult<EncodableValue>> result;
  std::vector<double> levels;
};

}  // namespace

void NativeChannel::Answer(LPARAM work, bool alive) {
  const std::unique_ptr<LevelsWork> done(reinterpret_cast<LevelsWork*>(work));
  if (alive) done->result->Success(done->levels.empty() ? EncodableValue() : EncodableValue(std::move(done->levels)));
}

NativeChannel::NativeChannel(flutter::BinaryMessenger* messenger, HWND window) : window_(window) {
  // Os motores rodam como processos separados e terminam junto com o aplicativo, mesmo se ele travar.
  job_ = ::CreateJobObjectW(nullptr, nullptr);
  JOBOBJECT_EXTENDED_LIMIT_INFORMATION limits = {};
  limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
  ::SetInformationJobObject(job_, JobObjectExtendedLimitInformation, &limits, sizeof(limits));
  channel_ = std::make_unique<flutter::MethodChannel<EncodableValue>>(messenger, "sonora/native", &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler([this](const auto& call, auto result) { Handle(call, std::move(result)); });
}

NativeChannel::~NativeChannel() {
  ClearNotice();
  ::SetThreadExecutionState(ES_CONTINUOUS);
  if (job_) ::CloseHandle(job_);
}

void NativeChannel::Handle(const flutter::MethodCall<EncodableValue>& call, std::unique_ptr<flutter::MethodResult<EncodableValue>> result) {
  static const EncodableMap none;
  const auto* given = call.arguments() ? std::get_if<EncodableMap>(call.arguments()) : nullptr;
  const EncodableMap& args = given ? *given : none;
  const std::string& method = call.method_name();

  if (method == "device") {
    result->Success(EncodableValue(DeviceInfo(Text(args, "path"))));
  } else if (method == "downloads") {
    PWSTR path = nullptr;
    const HRESULT ok = ::SHGetKnownFolderPath(FOLDERID_Downloads, 0, nullptr, &path);
    const std::string folder = SUCCEEDED(ok) ? Utf8(path) : std::string();
    ::CoTaskMemFree(path);
    result->Success(EncodableValue(folder));
  } else if (method == "pickFolder") {
    result->Success(EncodableValue(Pick(window_, true, Text(args, "title"), L"", L"")));
  } else if (method == "pickSave") {
    result->Success(EncodableValue(Pick(window_, false, L"", Text(args, "name"), Text(args, "ext"))));
  } else if (method == "levels") {
    auto* work = new LevelsWork{std::move(result), {}};
    std::thread([work, path = Text(args, "path"), window = window_]() {
      ::SetThreadPriority(::GetCurrentThread(), THREAD_PRIORITY_BELOW_NORMAL);
      const HRESULT com = ::CoInitializeEx(nullptr, COINIT_MULTITHREADED);
      work->levels = ReadLevels(path);
      if (SUCCEEDED(com)) ::CoUninitialize();
      if (!::PostMessageW(window, kAnswer, 0, reinterpret_cast<LPARAM>(work))) work->result.release();  // a janela já fechou
    }).detach();
  } else if (method == "calm") {
    BOOL moving = TRUE;
    ::SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &moving, 0);
    result->Success(EncodableValue(moving == FALSE));
  } else if (method == "reveal") {
    const std::wstring path = Text(args, "path");
    if (PIDLIST_ABSOLUTE item = ::ILCreateFromPathW(path.c_str())) {
      ::SHOpenFolderAndSelectItems(item, 0, nullptr, 0);
      ::ILFree(item);
    }
    result->Success();
  } else if (method == "openFolder") {
    ::ShellExecuteW(window_, L"explore", Text(args, "path").c_str(), nullptr, nullptr, SW_SHOWNORMAL);
    result->Success();
  } else if (method == "openUrl") {
    const std::wstring url = Text(args, "url");
    if (url.rfind(L"https://", 0) != 0) return result->Error("falha", "Endereço não permitido");
    ::ShellExecuteW(window_, L"open", url.c_str(), nullptr, nullptr, SW_SHOWNORMAL);
    result->Success();
  } else if (method == "installApk") {  // no Windows, abre o instalador da versão nova; quem confirma é a pessoa
    const auto code = reinterpret_cast<INT_PTR>(::ShellExecuteW(window_, L"open", Text(args, "path").c_str(), nullptr, nullptr, SW_SHOWNORMAL));
    if (code <= 32) return result->Error("falha", "O instalador não abriu");
    result->Success();
  } else if (method == "guard") {
    if (HANDLE child = ::OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE | PROCESS_SET_INFORMATION, FALSE, static_cast<DWORD>(Number(args, "pid")))) {
      ::AssignProcessToJobObject(job_, child);
      ::SetPriorityClass(child, BELOW_NORMAL_PRIORITY_CLASS);  // o resto do computador continua respondendo
      ::CloseHandle(child);
    }
    result->Success();
  } else if (method == "working") {
    ::SetThreadExecutionState(ES_CONTINUOUS | ES_SYSTEM_REQUIRED);  // o computador não dorme no meio do trabalho
    working_ = true;
    Progress(Number(args, "percent"));
    result->Success();
  } else if (method == "idle") {
    ::SetThreadExecutionState(ES_CONTINUOUS);
    working_ = false;
    Progress(-2);
    result->Success();
  } else if (method == "finished") {
    if (::GetForegroundWindow() != window_) Notice(Text(args, "title"), Text(args, "text"));
    result->Success();
  } else if (method == "askNotifications") {
    result->Success(EncodableValue(true));
  } else {
    result->NotImplemented();
  }
}

// Andamento no botão da barra de tarefas. -1: sem previsão; -2: nada acontecendo.
void NativeChannel::Progress(int percent) {
  ComPtr<ITaskbarList3> bar;
  if (FAILED(::CoCreateInstance(CLSID_TaskbarList, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&bar)))) return;
  if (percent < 0) {
    bar->SetProgressState(window_, percent == -1 ? TBPF_INDETERMINATE : TBPF_NOPROGRESS);
  } else {
    bar->SetProgressState(window_, TBPF_NORMAL);
    bar->SetProgressValue(window_, static_cast<ULONGLONG>(percent), 100);
  }
}

void NativeChannel::Notice(const std::wstring& title, const std::wstring& text) {
  ClearNotice();
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = window_;
  data.uID = 1;
  data.uFlags = NIF_ICON | NIF_TIP | NIF_INFO;
  data.hIcon = ::LoadIconW(::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  ::wcsncpy_s(data.szTip, L"Sonora AI", _TRUNCATE);
  ::wcsncpy_s(data.szInfoTitle, title.c_str(), _TRUNCATE);
  ::wcsncpy_s(data.szInfo, text.c_str(), _TRUNCATE);
  notice_ = ::Shell_NotifyIconW(NIM_ADD, &data) != FALSE;
  FLASHWINFO flash = {sizeof(flash), window_, FLASHW_TRAY | FLASHW_TIMERNOFG, 3, 0};
  ::FlashWindowEx(&flash);
}

bool NativeChannel::MayClose() const {
  return !working_ || ::MessageBoxW(window_, L"O Sonora ainda está trabalhando. Se fechar agora, a música em criação é perdida; um download continua depois de onde parou.\n\nFechar mesmo assim?", L"Sonora", MB_YESNO | MB_ICONQUESTION | MB_DEFBUTTON2) == IDYES;
}

void NativeChannel::ClearNotice() {
  if (!notice_) return;
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = window_;
  data.uID = 1;
  ::Shell_NotifyIconW(NIM_DELETE, &data);
  notice_ = false;
}

void NativeChannel::SavePlacement(HWND window) {
  WINDOWPLACEMENT place = {};
  place.length = sizeof(place);
  if (::GetWindowPlacement(window, &place)) ::RegSetKeyValueW(HKEY_CURRENT_USER, kKey, L"Janela", REG_BINARY, &place, sizeof(place));
}

void NativeChannel::RestorePlacement(HWND window) {
  WINDOWPLACEMENT place = {};
  DWORD size = sizeof(place);
  if (::RegGetValueW(HKEY_CURRENT_USER, kKey, L"Janela", RRF_RT_REG_BINARY, nullptr, &place, &size) != ERROR_SUCCESS || place.length != sizeof(place)) return;
  // Só volta se ainda houver um monitor nesse lugar. A janela continua oculta até o primeiro quadro.
  if (!::MonitorFromRect(&place.rcNormalPosition, MONITOR_DEFAULTTONULL)) return;
  const RECT& r = place.rcNormalPosition;
  ::SetWindowPos(window, nullptr, r.left, r.top, r.right - r.left, r.bottom - r.top, SWP_NOZORDER | SWP_NOACTIVATE);
}
