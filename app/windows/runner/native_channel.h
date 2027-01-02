#ifndef RUNNER_NATIVE_CHANNEL_H_
#define RUNNER_NATIVE_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <memory>
#include <string>

// Funções do Windows usadas pelo aplicativo. O lado Dart está em lib/services/native.dart.
class NativeChannel {
 public:
  NativeChannel(flutter::BinaryMessenger* messenger, HWND window);
  ~NativeChannel();

  void ClearNotice();

  // Há uma criação ou um download em andamento. Pergunta antes de fechar.
  bool MayClose() const;

  // Trabalho feito em outra linha de execução: a resposta volta à janela por esta mensagem.
  static constexpr UINT kAnswer = WM_APP + 41;
  static void Answer(LPARAM work, bool alive);
  static void SavePlacement(HWND window);
  static void RestorePlacement(HWND window);

 private:
  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void Progress(int percent);
  void Notice(const std::wstring& title, const std::wstring& text);

  HWND window_;
  HANDLE job_ = nullptr;
  bool notice_ = false;
  bool working_ = false;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
};

#endif  // RUNNER_NATIVE_CHANNEL_H_
