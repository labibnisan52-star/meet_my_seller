/// Follow & Connect data.
library;

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

/// Someone in a follower / connection list: a store or a buyer.
class SocialPerson {
  final String id;
  final String name;
  final String? logoUrl;
  final bool isVerified;
  final String? businessType;
  final bool isSeller;

  const SocialPerson({
    required this.id,
    required this.name,
    this.logoUrl,
    this.isVerified = false,
    this.businessType,
    this.isSeller = false,
  });

  String get initials {
    final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2);
    final s = words.map((w) => w[0].toUpperCase()).join();
    return s.isEmpty ? '?' : s;
  }

  factory SocialPerson.fromJson(Map<String, dynamic> j) => SocialPerson(
        id: j['id'] as String,
        name: (j['name'] as String?)?.trim().isNotEmpty == true ? j['name'] as String : 'User',
        logoUrl: j['logo_url'] as String?,
        isVerified: j['is_verified'] == true,
        businessType: j['business_type'] as String?,
        isSeller: j['is_seller'] == true,
      );
}

/// 'connected', 'requested' (I asked) or 'incoming' (they asked).
class ConnectStatus {
  final String id;
  final String status;
  const ConnectStatus(this.id, this.status);

  bool get isConnected => status == 'connected';
  bool get isRequested => status == 'requested';
  bool get isIncoming => status == 'incoming';

  static ConnectStatus? fromJson(Object? j) {
    if (j is! Map) return null;
    return ConnectStatus(j['id'] as String, j['status'] as String? ?? 'requested');
  }
}

/// A store page's counts and my relation to it.
class StoreSocial {
  final int followers;
  final int connections;
  final bool isFollowing;
  final ConnectStatus? connection;
  final bool isMe;

  const StoreSocial({
    this.followers = 0,
    this.connections = 0,
    this.isFollowing = false,
    this.connection,
    this.isMe = false,
  });

  StoreSocial copyWith({int? followers, bool? isFollowing, ConnectStatus? connection, bool clearConnection = false}) =>
      StoreSocial(
        followers: followers ?? this.followers,
        connections: connections,
        isFollowing: isFollowing ?? this.isFollowing,
        connection: clearConnection ? null : (connection ?? this.connection),
        isMe: isMe,
      );

  factory StoreSocial.fromJson(Map<String, dynamic> j) => StoreSocial(
        followers: (j['followers'] as num?)?.toInt() ?? 0,
        connections: (j['connections'] as num?)?.toInt() ?? 0,
        isFollowing: j['is_following'] == true,
        connection: ConnectStatus.fromJson(j['connection']),
        isMe: j['is_me'] == true,
      );
}

/// My own counts.
class SocialSummary {
  final int followers;
  final int following;
  final int connections;
  final int incomingRequests;

  const SocialSummary({this.followers = 0, this.following = 0, this.connections = 0, this.incomingRequests = 0});

  factory SocialSummary.fromJson(Map<String, dynamic> j) => SocialSummary(
        followers: (j['followers'] as num?)?.toInt() ?? 0,
        following: (j['following'] as num?)?.toInt() ?? 0,
        connections: (j['connections'] as num?)?.toInt() ?? 0,
        incomingRequests: (j['incoming_requests'] as num?)?.toInt() ?? 0,
      );
}

/// One row in Connections / Requests.
class ConnectionItem {
  final String id;
  final String status;
  final DateTime? since;
  final SocialPerson person;

  const ConnectionItem({required this.id, required this.status, this.since, required this.person});

  factory ConnectionItem.fromJson(Map<String, dynamic> j) => ConnectionItem(
        id: j['id'] as String,
        status: j['status'] as String? ?? 'connected',
        since: _date(j['since']),
        person: SocialPerson.fromJson(Map<String, dynamic>.from(j['person'] as Map)),
      );
}
