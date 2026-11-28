import 'package:meet_my_app_seller/models/product_summary.dart';

/// The store that wrote a post.
class PostAuthor {
  final String id;
  final String name;
  final String? logoUrl;
  final bool isVerified;
  final String? businessType;

  const PostAuthor({
    required this.id,
    required this.name,
    this.logoUrl,
    this.isVerified = false,
    this.businessType,
  });

  String get initials {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
    final letters = words.take(2).map((w) => w[0].toUpperCase()).join();
    return letters.isEmpty ? '?' : letters;
  }

  factory PostAuthor.fromJson(Map<String, dynamic> j) => PostAuthor(
        id: j['id'] as String,
        name: (j['company_name'] as String?) ?? 'Store',
        logoUrl: j['logo_url'] as String?,
        isVerified: j['is_verified'] as bool? ?? false,
        businessType: j['business_type'] as String?,
      );
}

/// A store update: text and/or photos, optionally tagging products.
class Post {
  final String id;
  final PostAuthor author;
  final String body;
  final List<String> imageUrls;
  final List<ProductSummary> products;
  final int interestedCount;
  final int commentCount;
  final bool isInterested;

  /// Written by the signed-in seller.
  final bool isMine;
  final DateTime createdAt;
  final DateTime? updatedAt;

  const Post({
    required this.id,
    required this.author,
    required this.body,
    required this.imageUrls,
    required this.products,
    required this.interestedCount,
    required this.commentCount,
    required this.isInterested,
    required this.isMine,
    required this.createdAt,
    this.updatedAt,
  });

  factory Post.fromJson(Map<String, dynamic> j) {
    final seller = j['seller'];
    return Post(
      id: j['id'] as String,
      author: seller is Map<String, dynamic>
          ? PostAuthor.fromJson(seller)
          : PostAuthor(id: j['seller_id'] as String? ?? '', name: 'Store'),
      body: j['body'] as String? ?? '',
      imageUrls: List<String>.from(j['image_urls'] ?? const []),
      products: ((j['products'] as List?) ?? const [])
          .map((e) => ProductSummary.fromJson(e as Map<String, dynamic>))
          .toList(),
      interestedCount: (j['interested_count'] as num?)?.toInt() ?? 0,
      commentCount: (j['comment_count'] as num?)?.toInt() ?? 0,
      isInterested: j['is_interested'] as bool? ?? false,
      isMine: j['is_mine'] as bool? ?? false,
      createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
      updatedAt: DateTime.tryParse(j['updated_at'] as String? ?? ''),
    );
  }

  Post copyWith({int? interestedCount, int? commentCount, bool? isInterested}) => Post(
        id: id,
        author: author,
        body: body,
        imageUrls: imageUrls,
        products: products,
        interestedCount: interestedCount ?? this.interestedCount,
        commentCount: commentCount ?? this.commentCount,
        isInterested: isInterested ?? this.isInterested,
        isMine: isMine,
        createdAt: createdAt,
        updatedAt: updatedAt,
      );
}

class PostComment {
  final String id;
  final String authorId;
  final String authorName;
  final String? authorLogoUrl;
  final String body;
  final DateTime createdAt;
  final bool isMine;
  final bool canDelete;

  /// The top-level comment this replies to (null for top-level comments).
  final String? parentId;
  final int likeCount;
  final bool isLiked;
  final int replyCount;

  const PostComment({
    required this.id,
    required this.authorId,
    required this.authorName,
    this.authorLogoUrl,
    required this.body,
    required this.createdAt,
    required this.isMine,
    required this.canDelete,
    this.parentId,
    this.likeCount = 0,
    this.isLiked = false,
    this.replyCount = 0,
  });

  PostComment copyWith({int? likeCount, bool? isLiked, int? replyCount}) => PostComment(
        id: id,
        authorId: authorId,
        authorName: authorName,
        authorLogoUrl: authorLogoUrl,
        body: body,
        createdAt: createdAt,
        isMine: isMine,
        canDelete: canDelete,
        parentId: parentId,
        likeCount: likeCount ?? this.likeCount,
        isLiked: isLiked ?? this.isLiked,
        replyCount: replyCount ?? this.replyCount,
      );

  factory PostComment.fromJson(Map<String, dynamic> j) {
    final author = (j['author'] as Map<String, dynamic>?) ?? const {};
    return PostComment(
      id: j['id'] as String,
      authorId: author['id'] as String? ?? j['user_id'] as String? ?? '',
      authorName: author['name'] as String? ?? 'MeetMyProduct user',
      authorLogoUrl: author['logo_url'] as String?,
      body: j['body'] as String? ?? '',
      createdAt: DateTime.tryParse(j['created_at'] as String? ?? '') ?? DateTime.now(),
      isMine: j['is_mine'] as bool? ?? false,
      canDelete: j['can_delete'] as bool? ?? false,
      parentId: j['parent_id'] as String?,
      likeCount: (j['like_count'] as num?)?.toInt() ?? 0,
      isLiked: j['is_liked'] as bool? ?? false,
      replyCount: (j['reply_count'] as num?)?.toInt() ?? 0,
    );
  }
}

/// "just now", "5m", "3h", "2d", then a date like "12 Oct" / "12 Oct 2025".
String timeAgo(DateTime time, {DateTime? now}) {
  final current = now ?? DateTime.now();
  final diff = current.difference(time.toLocal());
  if (diff.inMinutes < 1) return 'just now';
  if (diff.inHours < 1) return '${diff.inMinutes}m';
  if (diff.inDays < 1) return '${diff.inHours}h';
  if (diff.inDays < 7) return '${diff.inDays}d';
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  final t = time.toLocal();
  final date = '${t.day} ${months[t.month - 1]}';
  return t.year == current.year ? date : '$date ${t.year}';
}
