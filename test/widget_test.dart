import 'package:fanqie_uploader/models/chapter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('章节模型解析引擎返回数据', () {
    final chapter = Chapter.fromJson({
      'file': r'E:\chapters\第1章_开端.txt',
      'fileName': '第1章_开端.txt',
      'serial': 1,
      'title': '开端',
      'chars': 1200,
      'preview': '夜色沉沉',
      'warnings': <String>[],
    });

    expect(chapter.serial, 1);
    expect(chapter.title, '开端');
    expect(chapter.chars, 1200);
    expect(chapter.toJobJson()['file'], chapter.file);
  });
}
