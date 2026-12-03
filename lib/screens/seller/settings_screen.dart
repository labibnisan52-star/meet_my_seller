import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:meet_my_app_seller/core/config/app_info.dart';
import 'package:meet_my_app_seller/providers/auth_provider.dart';
import 'package:meet_my_app_seller/screens/seller/edit_store_screen.dart';
import 'package:meet_my_app_seller/screens/seller/network_screen.dart';
import 'package:meet_my_app_seller/services/seller_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

const _kYellow = Color(0xFFFADB2A);
const _kNavy = Color(0xFF0F172A);
const _kSlate = Color(0xFF64748B);
const _kBorder = Color(0xFFE5E7EB);
const _kBg = Color(0xFFF6F4EF);
const _kDanger = Color(0xFFB91C1C);

/// Seller settings: account, business, notifications, privacy and help.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _sellerService = SellerService();
  String? _version;
  String _verification = 'none';
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((i) {
      if (mounted) setState(() => _version = '${i.version} (${i.buildNumber})');
    }).catchError((_) {});
    _loadVerification();
  }

  Future<void> _loadVerification() async {
    try {
      final v = await _sellerService.verification();
      if (mounted) setState(() => _verification = v.status);
    } catch (_) {}
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text), behavior: SnackBarBehavior.floating));

  /// Saves settings fields on the profile.
  Future<void> _save(Map<String, dynamic> changes, {String? done}) async {
    setState(() => _saving = true);
    final error = await context.read<AuthProvider>().updateSeller(changes);
    if (!mounted) return;
    setState(() => _saving = false);
    if (error != null) {
      _snack(error);
    } else if (done != null) {
      _snack(done);
    }
  }

  Future<void> _setNotification(String group, bool on) {
    final seller = context.read<AuthProvider>().seller;
    final prefs = {
      for (final g in const ['orders', 'messages', 'posts', 'network', 'rfqs']) g: seller?.notificationOn(g) ?? true,
      group: on,
    };
    return _save({'notification_prefs': prefs});
  }

  Future<void> _editDeliveryCharge() async {
    final current = context.read<AuthProvider>().seller?.defaultDeliveryCharge;
    final ctrl = TextEditingController(
      text: current == null || current == 0 ? '' : (current % 1 == 0 ? current.toInt().toString() : '$current'),
    );
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Default delivery charge'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Filled in automatically when you accept an order that has no delivery charge. '
              'You can still change it on each order.',
              style: TextStyle(color: _kSlate, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: const InputDecoration(prefixText: '৳ ', hintText: 'e.g. 120 (empty = none)'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (result == null || !mounted) return;
    if (result.isEmpty) return _save({'default_delivery_charge': null}, done: 'Default delivery charge removed');
    final value = double.tryParse(result);
    if (value == null || value < 0) return _snack('Enter a valid amount');
    await _save({'default_delivery_charge': value}, done: 'Default delivery charge saved');
  }

  Future<void> _open(Uri uri) async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) _snack('Could not open $uri');
  }

  Future<void> _logOut() async {
    final auth = context.read<AuthProvider>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text('You will need to log in again to manage your store.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Log out', style: TextStyle(color: _kDanger)),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    await auth.signOut();
  }

  Future<void> _deleteAccount() async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Delete account?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'This permanently deletes your store, products, posts, orders and chats. '
                'It cannot be undone.',
              ),
              const SizedBox(height: 12),
              const Text('Type DELETE to confirm', style: TextStyle(fontWeight: FontWeight.w700)),
              TextField(
                controller: ctrl,
                autofocus: true,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => setLocal(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            TextButton(
              onPressed: ctrl.text.trim().toUpperCase() == 'DELETE' ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Delete forever', style: TextStyle(color: _kDanger, fontWeight: FontWeight.w700)),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final auth = context.read<AuthProvider>();
    setState(() => _saving = true);
    try {
      await _sellerService.deleteAccount(ctrl.text.trim());
      if (!mounted) return;
      Navigator.of(context).popUntil((r) => r.isFirst);
      await auth.signOut();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        _snack(e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final seller = auth.seller;
    final delivery = seller?.defaultDeliveryCharge;
    final verifiedLabel = seller?.isVerified == true
        ? 'Verified'
        : switch (_verification) {
            'pending' => 'Under review',
            'rejected' => 'Not approved — tap to try again',
            _ => 'Upload a trade licence or NID',
          };
    final hasHelp = AppInfo.supportEmail.isNotEmpty || AppInfo.supportWhatsApp.isNotEmpty;

    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kYellow,
        foregroundColor: _kNavy,
        surfaceTintColor: Colors.transparent,
        title: const Text('Settings', style: TextStyle(fontWeight: FontWeight.w800)),
        bottom: _saving
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2, color: _kNavy, backgroundColor: Colors.transparent),
              )
            : null,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          _Section(
            title: 'Account',
            children: [
              _Tile(
                icon: Icons.mail_outline_rounded,
                title: seller?.displayName ?? 'Your store',
                subtitle: auth.email,
              ),
              _Tile(
                icon: Icons.storefront_outlined,
                title: 'Edit store profile',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const EditStoreScreen())),
              ),
              _Tile(
                icon: Icons.people_outline_rounded,
                title: 'My network',
                subtitle: 'Connections, requests and followers',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const NetworkScreen())),
              ),
            ],
          ),
          _Section(
            title: 'Business',
            children: [
              _Tile(
                icon: seller?.isVerified == true ? Icons.verified : Icons.verified_outlined,
                iconColor: seller?.isVerified == true ? Colors.blue : null,
                title: 'Get verified',
                subtitle: verifiedLabel,
                onTap: seller?.isVerified == true || _verification == 'pending'
                    ? null
                    : () async {
                        final sent = await Navigator.push<bool>(
                          context,
                          MaterialPageRoute(builder: (_) => const VerificationScreen()),
                        );
                        if (sent == true) _loadVerification();
                      },
              ),
              _Tile(
                icon: Icons.local_shipping_outlined,
                title: 'Default delivery charge',
                subtitle: delivery == null || delivery == 0
                    ? 'Not set'
                    : '৳${delivery % 1 == 0 ? delivery.toInt() : delivery}',
                onTap: _saving ? null : _editDeliveryCharge,
              ),
            ],
          ),
          _Section(
            title: 'Notifications',
            children: [
              for (final (group, label, sub) in const [
                ('orders', 'Orders', 'New orders, cancellations, incomplete orders'),
                ('messages', 'Messages', 'New chat messages'),
                ('posts', 'Posts', 'Comments, replies, likes and Interested'),
                ('network', 'Network', 'Followers and connection requests'),
                ('rfqs', 'RFQs', 'Buyers asking for quotes in your categories'),
              ])
                _SwitchTile(
                  title: label,
                  subtitle: sub,
                  value: seller?.notificationOn(group) ?? true,
                  onChanged: _saving ? null : (v) => _setNotification(group, v),
                ),
            ],
          ),
          _Section(
            title: 'Privacy',
            children: [
              _SwitchTile(
                title: 'Show my phone number',
                subtitle: 'On your public store page',
                value: seller?.showPhone ?? true,
                onChanged: _saving ? null : (v) => _save({'show_phone': v}),
              ),
            ],
          ),
          _Section(
            title: 'Help',
            children: [
              if (AppInfo.supportWhatsApp.isNotEmpty)
                _Tile(
                  icon: Icons.chat_outlined,
                  title: 'Contact support on WhatsApp',
                  onTap: () => _open(Uri.parse('https://wa.me/${AppInfo.supportWhatsApp}')),
                ),
              if (AppInfo.supportEmail.isNotEmpty)
                _Tile(
                  icon: Icons.support_agent_outlined,
                  title: 'Email support',
                  subtitle: AppInfo.supportEmail,
                  onTap: () => _open(Uri(scheme: 'mailto', path: AppInfo.supportEmail)),
                ),
              if (AppInfo.termsUrl.isNotEmpty)
                _Tile(
                  icon: Icons.description_outlined,
                  title: 'Terms of service',
                  onTap: () => _open(Uri.parse(AppInfo.termsUrl)),
                ),
              if (AppInfo.privacyUrl.isNotEmpty)
                _Tile(
                  icon: Icons.privacy_tip_outlined,
                  title: 'Privacy policy',
                  onTap: () => _open(Uri.parse(AppInfo.privacyUrl)),
                ),
              if (!hasHelp)
                const _Tile(icon: Icons.support_agent_outlined, title: 'Support', subtitle: 'Coming soon'),
              _Tile(icon: Icons.info_outline_rounded, title: 'App version', subtitle: _version ?? '…'),
            ],
          ),
          _Section(
            title: '',
            children: [
              _Tile(
                icon: Icons.logout_rounded,
                iconColor: _kDanger,
                title: 'Log out',
                titleColor: _kDanger,
                onTap: _logOut,
              ),
              _Tile(
                icon: Icons.delete_forever_outlined,
                iconColor: _kDanger,
                title: 'Delete account',
                titleColor: _kDanger,
                onTap: _saving ? null : _deleteAccount,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Get verified": upload 1–3 documents for an admin to review.
class VerificationScreen extends StatefulWidget {
  const VerificationScreen({super.key});

  @override
  State<VerificationScreen> createState() => _VerificationScreenState();
}

class _VerificationScreenState extends State<VerificationScreen> {
  final _picker = ImagePicker();
  final _noteCtrl = TextEditingController();
  final List<XFile> _files = [];
  bool _sending = false;

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final room = 3 - _files.length;
    if (room <= 0) return;
    final picked = await _picker.pickMultiImage(imageQuality: 85, maxWidth: 2000, limit: room > 1 ? room : null);
    if (picked.isEmpty || !mounted) return;
    setState(() => _files.addAll(picked.take(room)));
  }

  Future<void> _send() async {
    if (_files.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await SellerService().requestVerification(_files, note: _noteCtrl.text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('Sent. We will review your documents and verify your store.'),
        behavior: SnackBarBehavior.floating,
      ));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _kBg,
      appBar: AppBar(
        backgroundColor: _kYellow,
        foregroundColor: _kNavy,
        surfaceTintColor: Colors.transparent,
        title: const Text('Get verified', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Upload a photo of your trade licence, NID or other business document. '
            'Only our team can see it. Once approved, your store shows the Verified badge.',
            style: TextStyle(color: _kSlate, height: 1.45),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in _files)
                Chip(
                  label: Text(f.name.isEmpty ? 'Document' : f.name, overflow: TextOverflow.ellipsis),
                  onDeleted: _sending ? null : () => setState(() => _files.remove(f)),
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: _kBorder),
                ),
              if (_files.length < 3)
                ActionChip(
                  avatar: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                  label: Text(_files.isEmpty ? 'Add document photo' : 'Add another'),
                  onPressed: _sending ? null : _pick,
                  backgroundColor: Colors.white,
                  side: const BorderSide(color: _kBorder),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _noteCtrl,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Note (optional)',
              hintText: 'e.g. Trade licence no. 12345',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: _files.isEmpty || _sending ? null : _send,
              style: ElevatedButton.styleFrom(
                backgroundColor: _kYellow,
                foregroundColor: _kNavy,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
              child: _sending
                  ? const SizedBox(
                      width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: _kNavy))
                  : const Text('Send for review', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            ),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(title.toUpperCase(),
                  style: const TextStyle(color: _kSlate, fontSize: 12, fontWeight: FontWeight.w700, letterSpacing: 0.6)),
            ),
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _kBorder),
            ),
            child: Column(
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const Divider(height: 1, indent: 56, color: _kBorder),
                  children[i],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback? onTap;
  final Color? iconColor;
  final Color? titleColor;

  const _Tile({required this.icon, required this.title, this.subtitle, this.onTap, this.iconColor, this.titleColor});

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Icon(icon, color: iconColor ?? _kNavy),
      title: Text(title, style: TextStyle(fontWeight: FontWeight.w600, color: titleColor ?? _kNavy)),
      subtitle: subtitle == null ? null : Text(subtitle!, style: const TextStyle(color: _kSlate, fontSize: 12.5)),
      trailing: onTap == null ? null : const Icon(Icons.chevron_right_rounded, color: _kSlate),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const _SwitchTile({required this.title, required this.subtitle, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      value: value,
      onChanged: onChanged,
      activeThumbColor: Colors.white,
      activeTrackColor: _kYellow,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600, color: _kNavy)),
      subtitle: Text(subtitle, style: const TextStyle(color: _kSlate, fontSize: 12.5)),
    );
  }
}
