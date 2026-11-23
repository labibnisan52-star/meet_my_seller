import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/models/post.dart';
import 'package:meet_my_app_seller/services/post_service.dart';

const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kMuted = Color(0xFF94A3B8);
const _kYellow = Color(0xFFF5BA00);

/// Shows a post's comments with a box to add one. [onCountChanged] fires
/// whenever the number of comments is known to have changed.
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

class _CommentsSheetState extends State<_CommentsSheet> {
  final PostService _service = PostService();
  final TextEditingController _input = TextEditingController();

  List<PostComment> _comments = [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _service.fetchComments(widget.post.id);
      if (!mounted) return;
      setState(() => _comments = list);
      widget.onCountChanged(list.length);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final c = await _service.addComment(widget.post.id, text);
      if (!mounted) return;
      setState(() {
        _comments = [..._comments, c];
        _input.clear();
      });
      widget.onCountChanged(_comments.length);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not post comment: $e')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _delete(PostComment c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete comment?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: Color(0xFFDC2626)),
            ),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await _service.deleteComment(widget.post.id, c.id);
      if (!mounted) return;
      setState(() => _comments = _comments.where((x) => x.id != c.id).toList());
      widget.onCountChanged(_comments.length);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not delete: $e')));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.of(context).size.height * 0.75;
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SizedBox(
        height: height,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Text(
                    'Comments${_comments.isEmpty ? '' : ' (${_comments.length})'}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: _kNavy,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(child: _buildList()),
            const Divider(height: 1),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _input,
                        enabled: !_sending,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 1000,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: InputDecoration(
                          hintText: 'Write a comment…',
                          counterText: '',
                          isDense: true,
                          filled: true,
                          fillColor: const Color(0xFFF1F5F9),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(20),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    const SizedBox(width: 4),
                    _sending
                        ? const Padding(
                            padding: EdgeInsets.all(12),
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: _kNavy,
                              ),
                            ),
                          )
                        : IconButton(
                            tooltip: 'Send',
                            icon: const Icon(
                              Icons.send_rounded,
                              color: Color(0xFFB8860B),
                            ),
                            onPressed: _send,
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

  Widget _buildList() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: _kYellow));
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(color: _kSlate),
              ),
              TextButton(onPressed: _load, child: const Text('Try again')),
            ],
          ),
        ),
      );
    }
    if (_comments.isEmpty) {
      return const Center(
        child: Text(
          'No comments yet. Start the conversation.',
          style: TextStyle(color: _kSlate),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: _comments.length,
      separatorBuilder: (_, _) => const SizedBox(height: 2),
      itemBuilder: (_, i) {
        final c = _comments[i];
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: _kYellow,
            foregroundImage: c.authorLogoUrl == null
                ? null
                : NetworkImage(c.authorLogoUrl!),
            child: Text(
              c.authorName.isEmpty ? '?' : c.authorName[0].toUpperCase(),
              style: const TextStyle(
                color: _kNavy,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          title: Row(
            children: [
              Flexible(
                child: Text(
                  c.isMine ? '${c.authorName} (you)' : c.authorName,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    color: _kNavy,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                timeAgo(c.createdAt),
                style: const TextStyle(color: _kMuted, fontSize: 11.5),
              ),
            ],
          ),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              c.body,
              style: const TextStyle(
                color: Color(0xFF1F2937),
                fontSize: 13.5,
                height: 1.35,
              ),
            ),
          ),
          trailing: c.canDelete
              ? IconButton(
                  tooltip: 'Delete comment',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: _kMuted,
                  ),
                  onPressed: () => _delete(c),
                )
              : null,
        );
      },
    );
  }
}
