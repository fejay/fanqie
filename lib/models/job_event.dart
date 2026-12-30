class JobEvent {
  const JobEvent({required this.type, required this.data});

  final String type;
  final Map<String, dynamic> data;

  factory JobEvent.fromJson(Map<String, dynamic> json) {
    return JobEvent(type: (json['type'] ?? 'unknown').toString(), data: json);
  }

  int? get index => (data['index'] as num?)?.toInt();
  int? get total => (data['total'] as num?)?.toInt();
  int? get serial => (data['serial'] as num?)?.toInt();
  String get title => (data['title'] ?? '').toString();
  String get status => (data['status'] ?? '').toString();
  String get message => (data['message'] ?? '').toString();
  String get state => (data['state'] ?? '').toString();
}
