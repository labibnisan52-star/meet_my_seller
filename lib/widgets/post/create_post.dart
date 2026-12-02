import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/models/post.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/screens/create_post_screen.dart';
import 'package:meet_my_app_seller/screens/seller/profile/seller_store_page.dart';
import 'package:provider/provider.dart';

/// "Share an update" prompt shown above a list of posts.
class CreatePostCard extends StatelessWidget {
  /// Called with the new post once it is published.
  final ValueChanged<Post> onPosted;

  const CreatePostCard({super.key, required this.onPosted});

  Future<void> _open(BuildContext context) async {
    final post = await Navigator.push<Post>(
      context,
      MaterialPageRoute(builder: (_) => const CreatePostScreen()),
    );
    if (post != null) onPosted(post);
  }

  /// Opens the seller's own profile (the same page as the Profile tab).
  void _openProfile(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const Scaffold(body: SellerStorePage(isPreview: false))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final seller = context.watch<AuthProvider>().seller;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: () => _open(context),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFFE5E7EB)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Semantics(
                button: true,
                label: 'Open my profile',
                child: InkWell(
                  onTap: () => _openProfile(context),
                  customBorder: const CircleBorder(),
                  child: CircleAvatar(
                    radius: 20,
                    backgroundColor: const Color(0xFFFADB2A),
                    foregroundImage: seller?.logoUrl == null ? null : NetworkImage(seller!.logoUrl!),
                    child: Text(
                      seller?.initials ?? '?',
                      style: const TextStyle(color: Color(0xFF0F172A), fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    border: Border.all(color: const Color(0xFFE5E7EB)),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: const Text(
                    'Share an update with buyers…',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13.5),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.photo_library_outlined, color: Color(0xFF64748B)),
            ],
          ),
        ),
      ),
    );
  }
}
