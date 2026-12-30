class Chapter {
  const Chapter({
    required this.file,
    required this.fileName,
    required this.serial,
    required this.title,
    required this.chars,
    required this.preview,
    required this.warnings,
  });

  final String file;
  final String fileName;
  final int serial;
  final String title;
  final int chars;
  final String preview;
  final List<String> warnings;

  factory Chapter.fromJson(Map<String, dynamic> json) {
    return Chapter(
      file: (json['file'] ?? '').toString(),
      fileName: (json['fileName'] ?? '').toString(),
      serial: (json['serial'] as num?)?.toInt() ?? 0,
      title: (json['title'] ?? '').toString(),
      chars: (json['chars'] as num?)?.toInt() ?? 0,
      preview: (json['preview'] ?? '').toString(),
      warnings: ((json['warnings'] as List?) ?? const []).map((e) => e.toString()).toList(),
    );
  }

  Chapter copyWith({int? serial, String? title}) {
    return Chapter(
      file: file,
      fileName: fileName,
      serial: serial ?? this.serial,
      title: title ?? this.title,
      chars: chars,
      preview: preview,
      warnings: warnings,
    );
  }

  Map<String, dynamic> toJobJson() {
    return {
      'file': file,
      'serial': serial,
      'title': title,
      'chars': chars,
    };
  }
}
