/// Arquivos de modelo que o aplicativo baixa. Tamanho e código de verificação vêm do Hugging Face.
class ModelFile {
  const ModelFile(this.name, this.repo, this.size, this.sha256);
  final String name, repo, sha256;
  final int size;
  String get url => 'https://huggingface.co/$repo/resolve/main/$name';
}

enum ModelKind { music, lyrics }

class AiModel {
  const AiModel({required this.id, required this.kind, required this.name, required this.about, required this.files, required this.memoryMb, required this.quality, this.slow = false});
  final String id, name, about;
  final ModelKind kind;
  final List<ModelFile> files;

  /// Memória usada no pico, medida em um processador ARM com os mesmos arquivos.
  final int memoryMb;

  /// Ordem de qualidade dentro do tipo. Maior é melhor.
  final int quality;

  /// Lento demais para ser recomendado sozinho; fica para quem escolher.
  final bool slow;
  int get size => files.fold(0, (n, f) => n + f.size);
  ModelFile get main => files.first;
}

const _ace = 'Serveurperso/ACE-Step-1.5-GGUF';

/// Partes comuns a todos os modelos de música: entender a letra e transformar o resultado em áudio.
const musicParts = [
  ModelFile('Qwen3-Embedding-0.6B-Q8_0.gguf', _ace, 784144960, '972f23255e46adfe744a0eb9a0039f3c63988f65753b0968d776e8b27168c321'),
  ModelFile('vae-BF16.gguf', _ace, 337420928, '0599862ac5d15cd308e1d2e368373aea6c02e25ebd1737ad4a4562a0901b0ef8'),
];

const aiModels = [
  AiModel(id: 'ace-q4', kind: ModelKind.music, name: 'ACE-Step 1.5 Leve', about: 'Canta e toca. É o mais rápido e o que menos pesa.', memoryMb: 1900, quality: 1,
      files: [ModelFile('acestep-v15-turbo-Q4_K_M.gguf', _ace, 1445710272, '55b4d8514850f3d0f82536f37e99673aaf48df802b5ae5b153eea32a2e2daa5e'), ...musicParts]),
  AiModel(id: 'ace-q6', kind: ModelKind.music, name: 'ACE-Step 1.5 Equilibrado', about: 'Um pouco mais fiel ao modelo original, mas demora cerca de 30% a mais.', memoryMb: 2400, quality: 2, slow: true,
      files: [ModelFile('acestep-v15-turbo-Q6_K.gguf', _ace, 1970472064, '693fc82977d9af2b5569238e363c11ae9b055d464f036d51127fba4eab016693'), ...musicParts]),
  AiModel(id: 'ace-q8', kind: ModelKind.music, name: 'ACE-Step 1.5 Alta', about: 'Quase igual ao original, no mesmo tempo do Leve. Para celulares com 12 GB ou mais.', memoryMb: 3300, quality: 3,
      files: [ModelFile('acestep-v15-turbo-Q8_0.gguf', _ace, 2549528000, '288f708a61cfc241013a98a62f98ba331f83fe34d0d3559acdd9b0f6a2f7cd6b'), ...musicParts]),
  AiModel(id: 'ace-xl-q4', kind: ModelKind.music, name: 'ACE-Step 1.5 XL', about: 'Modelo duas vezes maior e bem mais lento. Para celulares com 16 GB.', memoryMb: 3900, quality: 4, slow: true,
      files: [ModelFile('acestep-v15-xl-turbo-Q4_K_M.gguf', _ace, 2989922688, '475e60e8644b1f91eebc0cd25f24c060bed06e64a862b4e60ffafe634c740478'), ...musicParts]),
  AiModel(id: 'gemma-e2b', kind: ModelKind.lyrics, name: 'Gemma 4 E2B', about: 'A melhor letra em português nos testes: rima e faz sentido.', memoryMb: 2200, quality: 2,
      files: [ModelFile('gemma-4-E2B-it-Q4_0.gguf', 'unsloth/gemma-4-E2B-it-GGUF', 3041378400, '31d3a3c630d4e71a7416498c42660dd3805066948acaec76a47e1ffac7010132')]),
  AiModel(id: 'qwen-2b', kind: ModelKind.lyrics, name: 'Qwen 3.5 2B', about: 'Cabe em celulares mais simples, mas a letra sai fraca e repetitiva.', memoryMb: 1600, quality: 1,
      files: [ModelFile('Qwen3.5-2B-Q4_0.gguf', 'unsloth/Qwen3.5-2B-GGUF', 1214873856, 'cd70221bebaee0503e0f6717e174250cd7825aa88438b3aabec9ad55731d9bb1')]),
];

AiModel? modelById(String? id) => aiModels.where((m) => m.id == id).firstOrNull;

enum Fit { good, tight, no }

/// O que o aplicativo lê do celular para escolher os modelos.
class Device {
  const Device({required this.name, required this.ramMb, required this.freeMb, required this.threads, required this.level, required this.libDir});
  final String name, libDir;
  final int ramMb, freeMb;

  /// Núcleos rápidos do processador.
  final int threads;

  /// Instruções do processador: 0 não atende, 1 básico, 2 com multiplicação de matrizes.
  final int level;

  factory Device.fromMap(Map<String, dynamic> m) {
    final features = ' ${m['features']} ', x86 = m['abi'] == 'x86_64';
    final level = x86 ? 1 : !features.contains(' asimddp ') || !features.contains(' asimdhp ') ? 0 : features.contains(' i8mm ') ? 2 : 1;
    return Device(name: m['name'] as String, ramMb: m['ramMb'] as int, freeMb: m['freeMb'] as int, threads: (m['fast'] as int).clamp(2, 8), level: level, libDir: m['libDir'] as String);
  }

  /// "8 GB" como o fabricante anuncia: o Android informa um pouco menos.
  int get ramGb {
    const sizes = [2, 3, 4, 6, 8, 12, 16, 18, 24, 32];
    return sizes.firstWhere((g) => ramMb <= g * 1024, orElse: () => ramMb ~/ 1024);
  }

  Fit fit(AiModel m) => level == 0 ? Fit.no : m.memoryMb <= ramMb * 0.40 ? Fit.good : m.memoryMb <= ramMb * 0.56 ? Fit.tight : Fit.no;

  /// O melhor que roda com folga; se nenhum tem folga, o mais leve que ainda cabe.
  AiModel? best(ModelKind kind) {
    final list = aiModels.where((m) => m.kind == kind && !m.slow).toList()..sort((a, b) => b.quality - a.quality);
    return list.where((m) => fit(m) == Fit.good).firstOrNull ?? list.reversed.where((m) => fit(m) == Fit.tight).firstOrNull;
  }
}
