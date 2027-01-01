import '../utils/words.dart';

/// The topics a post can have, in the order they are offered. The server
/// stores these values. [topicLabel] gives the words to show.
const List<String> postTopics = [
  'General',
  'Exercise Tips',
  'Speech Therapy',
  'Daily Living',
  'Questions',
];

const String defaultTopic = 'General';

/// [topic] in sentence case, as every other label in the app.
String topicLabel(String topic) => topic.isEmpty
    ? topic
    : topic[0].toUpperCase() + topic.substring(1).toLowerCase();

/// Orders of the feed.
enum FeedSort {
  newest('Newest first'),
  oldest('Oldest first'),
  mostLiked('Most liked'),
  mostDiscussed('Most comments');

  const FeedSort(this.label);

  final String label;

  int compare(CommunityPost a, CommunityPost b) => switch (this) {
    newest => b.createdAt.compareTo(a.createdAt),
    oldest => a.createdAt.compareTo(b.createdAt),
    mostLiked => b.likes.compareTo(a.likes),
    mostDiscussed => b.commentCount.compareTo(a.commentCount),
  };
}

DateTime _readTime(Object? value) => switch (value) {
  final DateTime time => time,
  final String text => DateTime.tryParse(text) ?? DateTime.now(),
  _ => DateTime.now(),
};

class CommunityPost {
  final String id;
  final String authorId;
  final String authorName;
  final String authorImage;
  final DateTime createdAt;
  String content;
  String? topic;
  int likes;
  int commentCount;
  bool isLiked;

  CommunityPost({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.content,
    required this.createdAt,
    this.authorImage = '',
    this.topic,
    this.likes = 0,
    this.commentCount = 0,
    this.isLiked = false,
  });

  factory CommunityPost.fromRow(Map<String, dynamic> row) => CommunityPost(
    id: row['id']?.toString() ?? '',
    authorId: row['user_id']?.toString() ?? '',
    authorName: row['user_name']?.toString() ?? 'Community member',
    authorImage: row['profile_image']?.toString() ?? '',
    content: row['content']?.toString() ?? '',
    createdAt: _readTime(row['created_at']),
    topic: row['category']?.toString(),
    likes: (row['likes'] as num?)?.toInt() ?? 0,
    commentCount: (row['comment_count'] as num?)?.toInt() ?? 0,
    isLiked: row['liked_by_me'] == true,
  );
}

class PostComment {
  final String id;
  final String authorId;
  final String authorName;
  final String authorImage;
  final String content;
  final DateTime createdAt;

  const PostComment({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.authorImage,
    required this.content,
    required this.createdAt,
  });

  factory PostComment.fromRow(Map<String, dynamic> row) => PostComment(
    id: row['id']?.toString() ?? '',
    authorId: row['user_id']?.toString() ?? '',
    authorName: row['user_name']?.toString() ?? 'Community member',
    authorImage: row['profile_image']?.toString() ?? '',
    content: row['content']?.toString() ?? '',
    createdAt: _readTime(row['created_at']),
  );
}

/// How long ago [time] was, in words. Older than a week shows the date.
String formatPostTime(DateTime time, {DateTime? now}) {
  final age = (now ?? DateTime.now()).difference(time);
  String ago(int count, String unit) => '${counted(count, unit)} ago';
  if (age.inMinutes < 1) return 'Just now';
  if (age.inMinutes < 60) return ago(age.inMinutes, 'minute');
  if (age.inHours < 24) return ago(age.inHours, 'hour');
  if (age.inDays < 7) return ago(age.inDays, 'day');
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final local = time.toLocal();
  return '${months[local.month - 1]} ${local.day}, ${local.year}';
}
