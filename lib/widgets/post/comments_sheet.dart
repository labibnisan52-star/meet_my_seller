import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/models/post.dart';
import 'package:meet_my_app_seller/services/post_service.dart';

const _kNavy = Color(0xFF0F172A);
const _muted = Color(0xFF64748B);
const _surface = Color(0xFFF5F3EF);
const _hairline = Color(0xFFE6E2DA);
const _gold = Color(0xFF6D5100);

/// Facebook-style comments on a post: Like and Reply on every comment,
/// replies grouped under their comment ("View N replies"). [onCountChanged]
/// fires with the total number of comments (including replies).
Future<void> showCommentsSheet(
  BuildContext context,
  Post post, {
  required ValueChanged<int> onCountChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => _CommentsSheet(post: post, onCountChanged: onCountChanged),
  );
}

class _CommentsSheet extends StatefulWidget {
  final Post post;
  final ValueChanged<int> onCountChanged;

  const _CommentsSheet({required this.post, required this.onCountChanged});

  @override
  State<_CommentsSheet> createState() => _CommentsSheetState();
}

class _Avatar extends StatelessWidget {
  final String name;
  final String? logoUrl;
  final double size;
  const _Avatar({required this.name, this.logoUrl, required this.size});

  @override
  Widget build(BuildContext context) {
    final initial = Center(
      child: Text(name.isEmpty ? '?' : name[0].toUpperCase(),
          style: TextStyle(fontSize: size * 0.4, fontWeight: FontWeight.w800, color: _gold)),
    );
    return Container(
      width: size,
      height: size,
      decoration: const BoxDecoration(color: Color(0xFFFFF4C2), shape: BoxShape.circle),
      clipBehavior: Clip.antiAlias,
      child: logoUrl == null ? initial : Image.network(logoUrl!, fit: BoxFit.cover, errorBuilder: (_, _, _) => initial),
    );
  }
}

/// A top-level comment and its (loaded) replies.
class _Thread {
  PostComment comment;
  List<PostComment>? replies;
  bool open = false;
  bool loading = false;
  _Thread(this.comment);

  int get replyCount => replies?.length ?? comment.replyCount;
}

class _CommentsSheetState extends State<_CommentsSheet> {
  final _service = PostService();
  final _input = TextEditingController();
  final _focus = FocusNode();
  List<_Thread>? _threads;
  String? _error;
  bool _sending = false;

  /// The thread being replied to, and who (for the "Replying to" bar).
  _Thread? _replyThread;
  String? _replyToName;

  int get _total => (_threads ?? []).fold(0, (n, t) => n + 1 + t.replyCount);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final list = await _service.fetchComments(widget.post.id);
      if (mounted) {
        setState(() => _threads = list.map(_Thread.new).toList());
        widget.onCountChanged(_total);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _openReplies(_Thread t) async {
    if (t.loading) return;
    setState(() {
      t.open = true;
      t.loading = t.replies == null;
    });
    if (t.replies != null) return;
    try {
      final replies = await _service.fetchReplies(widget.post.id, t.comment.id);
      if (mounted) setState(() => t.replies = replies);
    } catch (e) {
      if (mounted) _snack(e.toString());
    } finally {
      if (mounted) setState(() => t.loading = false);
    }
  }

  void _startReply(_Thread t, PostComment target) {
    final isReplyToReply = target.id != t.comment.id;
    setState(() {
      _replyThread = t;
      _replyToName = target.isMine ? 'yourself' : target.authorName;
    });
    if (t.replies == null) _openReplies(t);
    // Facebook style: replying to a reply mentions its author.
    if (isReplyToReply && !target.isMine) {
      final mention = '@${target.authorName} ';
      if (!_input.text.startsWith(mention)) {
        _input.text = mention + _input.text;
        _input.selection = TextSelection.collapsed(offset: _input.text.length);
      }
    }
    _focus.requestFocus();
  }

  void _cancelReply() => setState(() {
        _replyThread = null;
        _replyToName = null;
      });

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    final thread = _replyThread;
    setState(() => _sending = true);
    try {
      final c = await _service.addComment(widget.post.id, text, parentId: thread?.comment.id);
      if (!mounted) return;
      _input.clear();
      setState(() {
        if (thread != null) {
          (thread.replies ??= []).add(c);
          thread.open = true;
          thread.comment = thread.comment.copyWith(replyCount: thread.replies!.length);
        } else {
          (_threads ??= []).add(_Thread(c));
        }
        _replyThread = null;
        _replyToName = null;
      });
      widget.onCountChanged(_total);
    } catch (e) {
      if (mounted) _snack(e.toString());
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _toggleLike(PostComment c, void Function(PostComment) update) async {
    final want = !c.isLiked;
    // Optimistic; the server's count replaces it.
    update(c.copyWith(isLiked: want, likeCount: (c.likeCount + (want ? 1 : -1)).clamp(0, 1 << 30)));
    try {
      final (count, liked) = await _service.setCommentLiked(widget.post.id, c.id, want);
      if (mounted) update(c.copyWith(isLiked: liked, likeCount: count));
    } catch (e) {
      if (mounted) {
        update(c);
        _snack(e.toString());
      }
    }
  }

  Future<void> _delete(PostComment c, _Thread thread) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(c.id == thread.comment.id ? 'Delete this comment and its replies?' : 'Delete this reply?'),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep')),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: TextButton.styleFrom(foregroundColor: const Color(0xFFB3261E)),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await _service.deleteComment(widget.post.id, c.id);
      if (!mounted) return;
      setState(() {
        if (c.id == thread.comment.id) {
          _threads?.remove(thread);
        } else {
          thread.replies?.removeWhere((r) => r.id == c.id);
          thread.comment = thread.comment.copyWith(replyCount: thread.replies?.length ?? 0);
        }
      });
      widget.onCountChanged(_total);
    } catch (e) {
      if (mounted) _snack(e.toString());
    }
  }

  void _snack(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) {
    final threads = _threads;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.75,
        child: Column(
          children: [
            Expanded(
              child: threads == null
                  ? Center(
                      child: _error == null
                          ? const CircularProgressIndicator()
                          : Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_error!, textAlign: TextAlign.center),
                                const SizedBox(height: 12),
                                OutlinedButton(onPressed: _load, child: const Text('Try again')),
                              ],
                            ),
                    )
                  : threads.isEmpty
                      ? const Center(
                          child: Text('No comments yet.', style: TextStyle(color: _muted)),
                        )
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
                            children: [for (final t in threads) _buildThread(t)],
                          ),
                        ),
            ),
            if (_replyToName != null)
              Container(
                color: _surface,
                padding: const EdgeInsets.fromLTRB(16, 6, 4, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text.rich(TextSpan(
                        text: 'Replying to ',
                        style: const TextStyle(fontSize: 13, color: _muted),
                        children: [
                          TextSpan(
                            text: _replyToName,
                            style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy),
                          ),
                        ],
                      )),
                    ),
                    TextButton(onPressed: _cancelReply, child: const Text('Cancel')),
                  ],
                ),
              ),
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: _hairline))),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        focusNode: _focus,
                        maxLength: 1000,
                        minLines: 1,
                        maxLines: 4,
                        decoration: InputDecoration(
                          hintText: _replyToName == null ? 'Write a comment' : 'Write a reply',
                          counterText: '',
                          isDense: true,
                          filled: true,
                          fillColor: _surface,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(20), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    TextButton(
                      onPressed: _sending ? null : _send,
                      style: TextButton.styleFrom(foregroundColor: _gold),
                      child: _sending
                          ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                          : const Text('Send', style: TextStyle(fontWeight: FontWeight.w800)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildThread(_Thread t) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CommentRow(
            comment: t.comment,
            isPostAuthor: t.comment.authorId == widget.post.author.id,
            avatarSize: 38,
            onLike: () => _toggleLike(t.comment, (c) => setState(() => t.comment = c)),
            onReply: () => _startReply(t, t.comment),
            onDelete: t.comment.canDelete ? () => _delete(t.comment, t) : null,
          ),
          Padding(
            padding: const EdgeInsets.only(left: 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (t.open && t.replies != null)
                  for (var i = 0; i < t.replies!.length; i++)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: _CommentRow(
                        comment: t.replies![i],
                        isPostAuthor: t.replies![i].authorId == widget.post.author.id,
                        avatarSize: 28,
                        onLike: () => _toggleLike(t.replies![i], (c) {
                          final idx = t.replies!.indexWhere((r) => r.id == c.id);
                          if (idx >= 0) setState(() => t.replies![idx] = c);
                        }),
                        onReply: () => _startReply(t, t.replies![i]),
                        onDelete: t.replies![i].canDelete ? () => _delete(t.replies![i], t) : null,
                      ),
                    ),
                if (t.loading)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  )
                else if (!t.open && t.replyCount > 0)
                  TextButton(
                    onPressed: () => _openReplies(t),
                    style: TextButton.styleFrom(foregroundColor: _kNavy, padding: EdgeInsets.zero),
                    child: Text(
                      t.replyCount == 1 ? 'View 1 reply' : 'View ${t.replyCount} replies',
                      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CommentRow extends StatelessWidget {
  final PostComment comment;
  final bool isPostAuthor;
  final double avatarSize;
  final VoidCallback onLike;
  final VoidCallback onReply;
  final VoidCallback? onDelete;

  const _CommentRow({
    required this.comment,
    required this.isPostAuthor,
    required this.avatarSize,
    required this.onLike,
    required this.onReply,
    this.onDelete,
  });

  @override
  Widget build(BuildContext context) {
    final c = comment;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Avatar(name: c.authorName, logoUrl: c.authorLogoUrl, size: avatarSize),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              GestureDetector(
                onLongPress: onDelete,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 9),
                  decoration: BoxDecoration(color: _surface, borderRadius: BorderRadius.circular(16)),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text.rich(TextSpan(
                        text: c.isMine ? 'You' : c.authorName,
                        style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: _kNavy),
                        children: [
                          if (isPostAuthor)
                            const TextSpan(
                              text: '  Seller',
                              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _gold),
                            ),
                        ],
                      )),
                      const SizedBox(height: 2),
                      Text(c.body, style: const TextStyle(fontSize: 14, height: 1.4, color: _kNavy)),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 10, top: 4),
                child: Row(
                  children: [
                    Text(timeAgo(c.createdAt), style: const TextStyle(fontSize: 12, color: _muted)),
                    const SizedBox(width: 14),
                    _Action(label: 'Like', active: c.isLiked, onTap: onLike),
                    const SizedBox(width: 14),
                    _Action(label: 'Reply', onTap: onReply),
                    if (onDelete != null) ...[
                      const SizedBox(width: 14),
                      _Action(label: 'Delete', onTap: onDelete!),
                    ],
                    const Spacer(),
                    if (c.likeCount > 0)
                      Text(
                        c.likeCount == 1 ? '1 like' : '${c.likeCount} likes',
                        style: const TextStyle(fontSize: 12, color: _muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Action extends StatelessWidget {
  final String label;
  final bool active;
  final VoidCallback onTap;
  const _Action({required this.label, required this.onTap, this.active = false});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w800,
            color: active ? _gold : _muted,
          ),
        ),
      ),
    );
  }
}
