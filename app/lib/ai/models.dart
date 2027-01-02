import '../core/platform.dart';

/// Arquivos de modelo que o aplicativo baixa. Tamanho e código de verificação vêm do Hugging Face.
class ModelFile {
  const ModelFile(this.name, this.repo, this.size, this.sha256);
  final String name, repo, sha256;
  final int size;

  /// Sempre a mesma versão do arquivo: se o autor publicar outra, quem já instalou e quem vai instalar não são afetados.
  String get url => 'https://huggingface.co/$repo/resolve/${_versions[repo] ?? 'main'}/$name';
}

const _versions = {
  'Serveurperso/ACE-Step-1.5-GGUF': '666ac70204440867d8c01ba4b119cc79c95b370a',
  'unsloth/Qwen3.5-2B-GGUF': 'f6d5376be1edb4d416d56da11e5397a961aca8ae',
  'unsloth/gemma-4-E2B-it-GGUF': '0314792d7f1f7e229411f620751375812bb9faf2',
  'unsloth/gemma-4-E4B-it-GGUF': 'bfc15c382204943c3a8fff0c750b94ae2364d7a3',
  'unsloth/gemma-4-12b-it-GGUF': 'fc034cfff751157913579611efad8462ac1be606',
};

/// [planner]: arranjador, que planeja melodia e estrutura antes de a música ser criada. Só no computador.
enum ModelKind { music, lyrics, planner }

class AiModel {
  const AiModel({required this.id, required this.kind, required this.name, required this.about, required this.files, required this.memoryMb, required this.quality, this.slow = false, this.steps = 8, this.heavy = 1, this.desktopOnly = false, this.gpuMb = 0});
  final String id, name, about;
  final ModelKind kind;
  final List<ModelFile> files;

  /// Memória usada no pico, medida em um processador ARM com os mesmos arquivos.
  final int memoryMb;

  /// Ordem de qualidade dentro do tipo. Maior é melhor.
  final int quality;

  /// Lento demais para ser recomendado sozinho em um processador; fica para quem escolher.
  final bool slow;

  /// Etapas de criação para que o modelo foi treinado, e quanto cada uma pesa em relação ao modelo Leve.
  final int steps;
  final double heavy;
  final bool desktopOnly;

  /// Memória de vídeo estimada no pico.
  final int gpuMb;

  /// Modelos de muitas etapas: capricham mais, e demoram várias vezes mais.
  bool get studio => steps > 20;
  int get size => files.fold(0, (n, f) => n + f.size);
  ModelFile get main => files.first;
}

const _ace = 'Serveurperso/ACE-Step-1.5-GGUF';

/// Partes comuns a todos os modelos de música: entender a letra e transformar o resultado em áudio.
const musicParts = [
  ModelFile('Qwen3-Embedding-0.6B-Q8_0.gguf', _ace, 784144960, '972f23255e46adfe744a0eb9a0039f3c63988f65753b0968d776e8b27168c321'),
  ModelFile('vae-BF16.gguf', _ace, 337420928, '0599862ac5d15cd308e1d2e368373aea6c02e25ebd1737ad4a4562a0901b0ef8'),
];

const _allModels = [
  AiModel(id: 'ace-q4', kind: ModelKind.music, name: 'ACE-Step 1.5 Leve', about: 'Canta e toca. É o mais rápido e o que menos pesa.', memoryMb: 1900, quality: 1, gpuMb: 2400,
      files: [ModelFile('acestep-v15-turbo-Q4_K_M.gguf', _ace, 1445710272, '55b4d8514850f3d0f82536f37e99673aaf48df802b5ae5b153eea32a2e2daa5e'), ...musicParts]),
  AiModel(id: 'ace-q6', kind: ModelKind.music, name: 'ACE-Step 1.5 Equilibrado', about: 'Um pouco mais fiel ao modelo original, mas demora cerca de 30% a mais.', memoryMb: 2400, quality: 2, slow: true, heavy: 1.7, gpuMb: 2900,
      files: [ModelFile('acestep-v15-turbo-Q6_K.gguf', _ace, 1970472064, '693fc82977d9af2b5569238e363c11ae9b055d464f036d51127fba4eab016693'), ...musicParts]),
  AiModel(id: 'ace-q8', kind: ModelKind.music, name: 'ACE-Step 1.5 Alta', about: 'Quase igual ao original, no mesmo tempo do Leve. Pede 12 GB de memória, ou uma placa de vídeo com 4 GB.', memoryMb: 3300, quality: 3, gpuMb: 3400,
      files: [ModelFile('acestep-v15-turbo-Q8_0.gguf', _ace, 2549528000, '288f708a61cfc241013a98a62f98ba331f83fe34d0d3559acdd9b0f6a2f7cd6b'), ...musicParts]),
  AiModel(id: 'ace-xl-q4', kind: ModelKind.music, name: 'ACE-Step 1.5 XL', about: 'Modelo duas vezes maior. Lento no processador; bom para placas de vídeo com 6 GB.', memoryMb: 3900, quality: 4, slow: true, heavy: 2.2, gpuMb: 4300,
      files: [ModelFile('acestep-v15-xl-turbo-Q4_K_M.gguf', _ace, 2989922688, '475e60e8644b1f91eebc0cd25f24c060bed06e64a862b4e60ffafe634c740478'), ...musicParts]),
  AiModel(id: 'ace-xl-q8', kind: ModelKind.music, name: 'ACE-Step 1.5 XL Alta', about: 'O XL quase igual ao original. Para placas de vídeo com 8 GB ou mais.', memoryMb: 6400, quality: 5, slow: true, heavy: 2.2, desktopOnly: true, gpuMb: 6600,
      files: [ModelFile('acestep-v15-xl-turbo-Q8_0.gguf', _ace, 5305828736, '4f1044fb646374fb5730e10f64325766883eb2fc02a643c1b403f2d61f39dc19'), ...musicParts]),
  AiModel(id: 'ace-sft-q8', kind: ModelKind.music, name: 'ACE-Step 1.5 Estúdio', about: 'Cria em 50 etapas, em vez de 8. Leva cerca de 5 vezes mais tempo; use com placa de vídeo.', memoryMb: 3300, quality: 6, slow: true, steps: 50, desktopOnly: true, gpuMb: 3400,
      files: [ModelFile('acestep-v15-sft-Q8_0.gguf', _ace, 2549527936, '17f1984e48aaab27b3eb8ccbf0b754a6656e677884c60ea7003845cfc0059b70'), ...musicParts]),
  AiModel(id: 'ace-xl-sft-q8', kind: ModelKind.music, name: 'ACE-Step 1.5 XL Estúdio', about: 'O maior da lista, em 50 etapas. Para placas de vídeo fortes, com 8 GB ou mais.', memoryMb: 6400, quality: 7, slow: true, steps: 50, heavy: 2.2, desktopOnly: true, gpuMb: 6600,
      files: [ModelFile('acestep-v15-xl-sft-Q8_0.gguf', _ace, 5305828704, 'd7b06fadab214375ef5ebcfa44bf4a10489ea364b119f5b9ecbcd870408bdab9'), ...musicParts]),
  AiModel(id: 'lm-17b', kind: ModelKind.planner, name: 'Arranjador 1.7B', about: 'Planeja melodia e estrutura antes de criar a música.', memoryMb: 2900, quality: 1, desktopOnly: true, gpuMb: 2900,
      files: [ModelFile('acestep-5Hz-lm-1.7B-Q8_0.gguf', _ace, 1975837568, '726f99a82f050b32ebc5c5e36acaa9d7acd06bfe5e579a62b00e0d0d6d0b7ec6')]),
  AiModel(id: 'lm-4b', kind: ModelKind.planner, name: 'Arranjador 4B', about: 'O maior arranjador. Mais lento, indicado para placa de vídeo.', memoryMb: 5600, quality: 2, slow: true, desktopOnly: true, gpuMb: 5600,
      files: [ModelFile('acestep-5Hz-lm-4B-Q8_0.gguf', _ace, 4457323648, '972f91147a167f0c041f1b158d67985a82c0f6a852e68cdf70e46030cf08b1bc')]),
  AiModel(id: 'gemma-e2b', kind: ModelKind.lyrics, name: 'Gemma 4 E2B', about: 'A melhor letra em português nos testes: rima e faz sentido.', memoryMb: 2200, quality: 2,
      files: [ModelFile('gemma-4-E2B-it-Q4_0.gguf', 'unsloth/gemma-4-E2B-it-GGUF', 3041378400, '31d3a3c630d4e71a7416498c42660dd3805066948acaec76a47e1ffac7010132')]),
  AiModel(id: 'gemma-e4b', kind: ModelKind.lyrics, name: 'Gemma 4 E4B', about: 'Maior que o E2B, com versos mais variados.', memoryMb: 5300, quality: 3, desktopOnly: true, gpuMb: 5300,
      files: [ModelFile('gemma-4-E4B-it-Q4_0.gguf', 'unsloth/gemma-4-E4B-it-GGUF', 4836002944, '4a403d2e4d80281063e4f517b1c061ded8476b4011a4fc2ba7dbff707075547e')]),
  AiModel(id: 'gemma-12b', kind: ModelKind.lyrics, name: 'Gemma 4 12B', about: 'A letra mais natural nos testes, com rimas que fecham. Lento no processador.', memoryMb: 7900, quality: 4, slow: true, desktopOnly: true, gpuMb: 7900,
      files: [ModelFile('gemma-4-12b-it-Q4_0.gguf', 'unsloth/gemma-4-12b-it-GGUF', 6738475840, '7cef807d864aed1cbb9b93623df3724bb5d19a943fca01c56146dda78004233a')]),
  AiModel(id: 'qwen-2b', kind: ModelKind.lyrics, name: 'Qwen 3.5 2B', about: 'O mais leve, mas a letra sai fraca e repetitiva.', memoryMb: 1600, quality: 1,
      files: [ModelFile('Qwen3.5-2B-Q4_0.gguf', 'unsloth/Qwen3.5-2B-GGUF', 1214873856, 'cd70221bebaee0503e0f6717e174250cd7825aa88438b3aabec9ad55731d9bb1')]),
];

/// Os modelos que fazem sentido no aparelho em uso.
List<AiModel> get aiModels => desktop ? _allModels : [for (final m in _allModels) if (!m.desktopOnly) m];

AiModel? modelById(String? id) => _allModels.where((m) => m.id == id).firstOrNull;

enum Fit { good, tight, no }

/// Placa de vídeo que o motor consegue usar.
class Gpu {
  const Gpu(this.id, this.name, this.vramMb);
  final String id, name;
  final int vramMb;

  /// Vulkan emulado pelo processador: aparece na lista, mas é lento.
  bool get software => RegExp('llvmpipe|lavapipe|swiftshader|basic render', caseSensitive: false).hasMatch(name);

  /// Vídeo embutido no processador, que divide a memória com ele.
  bool get integrated {
    final n = name.toLowerCase().replaceAll(RegExp(r'\((tm|r)\)'), '');
    if (n.contains('intel')) return !RegExp(r'\barc (pro )?[ab]\d{2,3}\b').hasMatch(n); // Arc A770 e B580 são placas; "Arc Graphics" e "Arc 140V" vêm no processador
    return RegExp(r'radeon.*\bgraphics$|radeon \d{3}m\b').hasMatch(n.trim());
  }

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'vram': vramMb};
  factory Gpu.fromJson(Map<String, dynamic> j) => Gpu(j['id'] as String, j['name'] as String, j['vram'] as int);

  /// Lê a resposta do motor, como "  Vulkan0: NVIDIA GeForce RTX 3060 (12288 MiB, 11500 MiB free)".
  static List<Gpu> parse(String text) => [
        for (final m in RegExp(r'^\s*(Vulkan\d+|CUDA\d+): (.+?) \((\d+) MiB', multiLine: true).allMatches(text)) Gpu(m.group(1)!, m.group(2)!.trim(), int.parse(m.group(3)!)),
      ];
}

/// O que o aplicativo lê do aparelho para escolher os modelos.
class Device {
  const Device({required this.name, required this.ramMb, required this.freeMb, required this.threads, required this.level, required this.libDir, this.cpu = '', this.gpu});
  final String name, libDir, cpu;
  final int ramMb, freeMb;

  /// Núcleos rápidos do processador.
  final int threads;

  /// Instruções do processador: 0 não atende, 1 básico, 2 com multiplicação de matrizes.
  final int level;

  /// Placa de vídeo em uso. Nulo: processador.
  final Gpu? gpu;

  factory Device.fromMap(Map<String, dynamic> m) {
    final features = ' ${m['features']} ', x86 = m['abi'] == 'x86_64';
    final level = x86 ? 1 : !features.contains(' asimddp ') || !features.contains(' asimdhp ') ? 0 : features.contains(' i8mm ') ? 2 : 1;
    return Device(name: m['name'] as String, ramMb: m['ramMb'] as int, freeMb: m['freeMb'] as int, threads: (m['fast'] as int).clamp(2, 8), level: level, libDir: m['libDir'] as String);
  }

  factory Device.fromWindows(Map<String, dynamic> m, String libDir) => Device(name: m['name'] as String, cpu: (m['cpu'] as String).replaceAll(RegExp(r'\((R|TM)\)|\s+(CPU )?@.*$'), '').replaceAll(RegExp(r'\s+'), ' ').trim(),
      ramMb: m['ramMb'] as int, freeMb: m['freeMb'] as int, threads: (m['fast'] as int).clamp(2, 64), level: 1, libDir: libDir);

  Device using({Gpu? gpu, int? threads}) => Device(name: name, cpu: cpu, ramMb: ramMb, freeMb: freeMb, threads: threads ?? this.threads, level: level, libDir: libDir, gpu: gpu);

  /// "8 GB" como o fabricante anuncia: o sistema informa um pouco menos.
  int get ramGb {
    const sizes = [2, 3, 4, 6, 8, 12, 16, 18, 24, 32, 48, 64, 96, 128];
    return sizes.firstWhere((g) => ramMb <= g * 1024, orElse: () => ramMb ~/ 1024);
  }

  Fit fit(AiModel m) {
    if (level == 0) return Fit.no;
    Fit within(int need, int have, double good, double tight) => need <= have * good ? Fit.good : need <= have * tight ? Fit.tight : Fit.no;
    if (!desktop) return within(m.memoryMb, ramMb, 0.40, 0.56);
    final byRam = within(m.memoryMb, ramMb, 0.50, 0.70);
    if (gpu == null) return byRam;
    final byGpu = within(m.gpuMb, gpu!.vramMb, 0.86, 1);
    // O modelo de letras divide o peso entre a placa e a memória; o de música precisa caber inteiro na placa.
    return m.kind == ModelKind.lyrics && byRam.index < byGpu.index ? byRam : byGpu;
  }

  /// O melhor que roda com folga; se nenhum tem folga, o mais leve que ainda cabe.
  AiModel? best(ModelKind kind) {
    final list = aiModels.where((m) => m.kind == kind && !m.studio && (!m.slow || gpu != null)).toList()..sort((a, b) => b.quality - a.quality);
    return list.where((m) => fit(m) == Fit.good).firstOrNull ?? list.reversed.where((m) => fit(m) == Fit.tight).firstOrNull;
  }
}
