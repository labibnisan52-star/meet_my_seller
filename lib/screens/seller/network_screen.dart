import 'package:flutter/material.dart';
import 'package:meet_my_app_seller/models/social.dart';
import 'package:meet_my_app_seller/screens/seller/chat/seller_chat_screen.dart';
import 'package:meet_my_app_seller/screens/seller/profile/seller_store_page.dart';
import 'package:meet_my_app_seller/services/social_service.dart';

const _kYellow = Color(0xFFFADB2A);
const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE5E7EB);
const _kBg = Color(0xFFF6F4EF);

enum NetworkTab { requests, connections, followers, following }

/// My network: connection requests, connections, followers and the stores
/// I follow.
class NetworkScreen extends StatefulWidget {
  final NetworkTab initialTab;
  const NetworkScreen({super.key, this.initialTab = NetworkTab.requests});

  @override
  State<NetworkScreen> createState() => _NetworkScreenState();
}

class _NetworkScreenState extends State<NetworkScreen> with SingleTickerProviderStateMixin {
  final _service = SocialService();
  late final TabController _tabs =
      TabController(length: NetworkTab.values.length, vsync: this, initialIndex: widget.initialTab.index);

  List<ConnectionItem>? _incoming;
  List<ConnectionItem>? _outgoing;
  List<ConnectionItem>? _connected;
  List<SocialPerson>? _followers;
  List<SocialPerson>? _following;
  String? _error;
  final Set<String> _busy = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final r = await Future.wait([
        _service.connections('incoming'),
        _service.connections('outgoing'),
        _service.connections('connected'),
        _service.followers(),
        _service.following(),
      ]);
      if (!mounted) return;
      setState(() {
        _incoming = r[0] as List<ConnectionItem>;
        _outgoing = r[1] as List<ConnectionItem>;
        _connected = r[2] as List<ConnectionItem>;
        _followers = r[3] as List<SocialPerson>;
        _following = r[4] as List<SocialPerson>;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _act(String id, Future<void> Function() action, String done) async {
    setState(() => _busy.add(id));
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(done), behavior: SnackBarBehavior.floating));
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(e.toString()), behavior: SnackBarBehavior.floating));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(id));
    }
  }

  Future<void> _openPerson(SocialPerson p) async {
    if (!p.isSeller) return; // buyers have no store page
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => SellerStorePage(isPreview: true, sellerId: p.id)),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final requests = (_incoming?.length ?? 0);
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kYellow,
        foregroundColor: _kNavy,
        surfaceTintColor: Colors.transparent,
        title: const Text('My network', style: TextStyle(fontWeight: FontWeight.w800)),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: _kNavy,
          unselectedLabelColor: const Color(0xFF57534E),
          indicatorColor: _kNavy,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          tabs: [
            Tab(text: requests > 0 ? 'Requests ($requests)' : 'Requests'),
            Tab(text: 'Connections${_connected == null ? '' : ' (${_connected!.length})'}'),
            Tab(text: 'Followers${_followers == null ? '' : ' (${_followers!.length})'}'),
            Tab(text: 'Following${_following == null ? '' : ' (${_following!.length})'}'),
          ],
        ),
      ),
      body: _error != null && _incoming == null
          ? _Message(text: _error!, action: TextButton(onPressed: _load, child: const Text('Try again')))
          : TabBarView(
              controller: _tabs,
              children: [
                _buildRequests(),
                _buildList(
                  _connected,
                  empty: 'No connections yet. Open a store and tap Connect.',
                  rowFor: (c) => _PersonRow(
                    person: c.person,
                    onTap: () => _openPerson(c.person),
                    trailing: _busy.contains(c.id)
                        ? const _Spinner()
                        : PopupMenuButton<String>(
                            tooltip: 'More',
                            onSelected: (v) {
                              if (v == 'message') openChatWithSeller(context, sellerId: c.person.id);
                              if (v == 'remove') _act(c.id, () => _service.remove(c.id), 'Connection removed');
                            },
                            itemBuilder: (_) => [
                              if (c.person.isSeller) const PopupMenuItem(value: 'message', child: Text('Message')),
                              const PopupMenuItem(value: 'remove', child: Text('Remove connection')),
                            ],
                          ),
                  ),
                ),
                _buildList(
                  _followers?.map((p) => ConnectionItem(id: p.id, status: '', person: p)).toList(),
                  empty: 'No followers yet. Buyers and sellers can follow your store from your store page.',
                  rowFor: (c) => _PersonRow(person: c.person, onTap: () => _openPerson(c.person)),
                ),
                _buildList(
                  _following?.map((p) => ConnectionItem(id: p.id, status: '', person: p)).toList(),
                  empty: 'You don\'t follow any stores yet.',
                  rowFor: (c) => _PersonRow(
                    person: c.person,
                    onTap: () => _openPerson(c.person),
                    trailing: _busy.contains(c.id)
                        ? const _Spinner()
                        : TextButton(
                            onPressed: () => _act(c.id, () => _service.unfollow(c.person.id), 'Unfollowed'),
                            child: const Text('Unfollow', style: TextStyle(color: _kSlate)),
                          ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildRequests() {
    final incoming = _incoming, outgoing = _outgoing;
    if (incoming == null || outgoing == null) return const Center(child: CircularProgressIndicator(color: _kNavy));
    if (incoming.isEmpty && outgoing.isEmpty) {
      return RefreshIndicator(onRefresh: _load, child: const _Message(text: 'No connection requests right now.'));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (incoming.isNotEmpty) ...[
            const _SectionLabel('Wants to connect with you'),
            for (final c in incoming)
              _PersonRow(
                person: c.person,
                onTap: () => _openPerson(c.person),
                trailing: _busy.contains(c.id)
                    ? const _Spinner()
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () => _act(c.id, () => _service.remove(c.id), 'Request declined'),
                            child: const Text('Decline', style: TextStyle(color: _kSlate)),
                          ),
                          FilledButton(
                            onPressed: () => _act(c.id, () => _service.accept(c.id), 'Connected with ${c.person.name}'),
                            style: FilledButton.styleFrom(
                              backgroundColor: _kYellow,
                              foregroundColor: _kNavy,
                              visualDensity: VisualDensity.compact,
                            ),
                            child: const Text('Accept', style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ],
                      ),
              ),
            const SizedBox(height: 16),
          ],
          if (outgoing.isNotEmpty) ...[
            const _SectionLabel('Requests you sent'),
            for (final c in outgoing)
              _PersonRow(
                person: c.person,
                onTap: () => _openPerson(c.person),
                trailing: _busy.contains(c.id)
                    ? const _Spinner()
                    : TextButton(
                        onPressed: () => _act(c.id, () => _service.remove(c.id), 'Request cancelled'),
                        child: const Text('Cancel', style: TextStyle(color: _kSlate)),
                      ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildList(
    List<ConnectionItem>? items, {
    required String empty,
    required Widget Function(ConnectionItem) rowFor,
  }) {
    if (items == null) return const Center(child: CircularProgressIndicator(color: _kNavy));
    return RefreshIndicator(
      onRefresh: _load,
      child: items.isEmpty
          ? _Message(text: empty)
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [for (final c in items) rowFor(c)],
            ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  final SocialPerson person;
  final VoidCallback? onTap;
  final Widget? trailing;
  const _PersonRow({required this.person, this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final p = person;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _kBorder),
      ),
      child: ListTile(
        onTap: p.isSeller ? onTap : null,
        contentPadding: const EdgeInsets.only(left: 12, right: 6),
        leading: CircleAvatar(
          backgroundColor: _kYellow,
          foregroundImage: p.logoUrl == null ? null : NetworkImage(p.logoUrl!),
          child: Text(p.initials, style: const TextStyle(color: _kNavy, fontWeight: FontWeight.w800, fontSize: 13)),
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(p.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w700, color: _kNavy)),
            ),
            if (p.isVerified) ...[
              const SizedBox(width: 4),
              const Icon(Icons.verified, size: 16, color: Colors.blue),
            ],
          ],
        ),
        subtitle: Text(
          p.isSeller ? (p.businessType ?? 'Seller') : 'Buyer',
          style: const TextStyle(color: _kSlate, fontSize: 12.5),
        ),
        trailing: trailing,
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;
  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8, left: 2),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.w800, color: _kNavy, fontSize: 14)),
      );
}

class _Spinner extends StatelessWidget {
  const _Spinner();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.all(12),
        child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: _kNavy)),
      );
}

class _Message extends StatelessWidget {
  final String text;
  final Widget? action;
  const _Message({required this.text, this.action});

  @override
  Widget build(BuildContext context) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(32, 100, 32, 32),
        children: [
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: _kSlate, fontSize: 14, height: 1.4)),
          if (action != null) Center(child: action),
        ],
      );
}
