class Book {
  const Book({required this.bookId, required this.title, this.latestChapter = ''});

  final String bookId;
  final String title;
  final String latestChapter;

  factory Book.fromJson(Map<String, dynamic> json) {
    return Book(
      bookId: (json['bookId'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      latestChapter: (json['latestChapter'] ?? '').toString(),
    );
  }
}
