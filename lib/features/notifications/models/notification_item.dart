import 'package:intl/intl.dart';
import '../../../core/utils/date_formatter.dart';

class NotificationItem {
  final int id;
  final int businessId;
  final int? affiliateId;
  final String category;
  final String type;
  final String title;
  final String body;
  final String? actionRoute;
  final Map<String, dynamic>? actionPayload;
  final DateTime? readAt;
  final DateTime createdAt;
  final Map<String, dynamic>? affiliate;

  NotificationItem({
    required this.id,
    required this.businessId,
    this.affiliateId,
    required this.category,
    required this.type,
    required this.title,
    required this.body,
    this.actionRoute,
    this.actionPayload,
    this.readAt,
    required this.createdAt,
    this.affiliate,
  });

  bool get isRead => readAt != null;

  static String _localTimeZoneAbbreviation(DateTime localDt) {
    final offsetHours = localDt.timeZoneOffset.inMinutes;
    if (offsetHours == 420) return 'WIB';
    if (offsetHours == 480) return 'WITA';
    if (offsetHours == 540) return 'WIT';
    final name = localDt.timeZoneName.trim();
    return name.isNotEmpty ? name : 'WIB';
  }

  String get timeAgo => formatTimeAgo(now: DateTime.now());

  String formatTimeAgo({required DateTime now}) {
    final localNow = now.toLocal();
    final localCreatedAt = createdAt.toLocal();
    final difference = localNow.difference(localCreatedAt);

    final todayDate = DateTime(localNow.year, localNow.month, localNow.day);
    final createdDate = DateTime(
      localCreatedAt.year,
      localCreatedAt.month,
      localCreatedAt.day,
    );
    final calendarDays = todayDate.difference(createdDate).inDays;

    if (difference.inSeconds < 60) {
      return 'Baru saja';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes} mnt lalu';
    } else if (calendarDays == 0) {
      return '${difference.inHours} jam lalu';
    } else if (calendarDays == 1) {
      final tz = _localTimeZoneAbbreviation(localCreatedAt);
      return 'Kemarin, ${DateFormat('HH:mm').format(localCreatedAt)} $tz';
    } else if (calendarDays < 7) {
      return '$calendarDays hari lalu';
    } else {
      return DateFormat('d MMM yyyy, HH:mm').format(localCreatedAt);
    }
  }

  factory NotificationItem.fromJson(Map<String, dynamic> json) {
    return NotificationItem(
      id: json['id'] as int,
      businessId: json['business_id'] as int,
      affiliateId: json['affiliate_id'] as int?,
      category: (json['category'] as String?) ?? 'system',
      type: (json['type'] as String?) ?? 'generic',
      title: (json['title'] as String?) ?? 'Pemberitahuan',
      body: (json['body'] as String?) ?? '',
      actionRoute: json['action_route'] as String?,
      actionPayload: json['action_payload'] is Map<String, dynamic>
          ? json['action_payload'] as Map<String, dynamic>
          : (json['action_payload'] is Map ? Map<String, dynamic>.from(json['action_payload'] as Map) : null),
      readAt: DateFormatter.parseLocal(json['read_at']),
      createdAt: DateFormatter.parseLocal(json['created_at']) ?? DateTime.now(),
      affiliate: json['affiliate'] is Map ? Map<String, dynamic>.from(json['affiliate'] as Map) : null,
    );
  }

  NotificationItem copyWith({
    int? id,
    int? businessId,
    int? affiliateId,
    String? category,
    String? type,
    String? title,
    String? body,
    String? actionRoute,
    Map<String, dynamic>? actionPayload,
    DateTime? readAt,
    DateTime? createdAt,
    Map<String, dynamic>? affiliate,
  }) {
    return NotificationItem(
      id: id ?? this.id,
      businessId: businessId ?? this.businessId,
      affiliateId: affiliateId ?? this.affiliateId,
      category: category ?? this.category,
      type: type ?? this.type,
      title: title ?? this.title,
      body: body ?? this.body,
      actionRoute: actionRoute ?? this.actionRoute,
      actionPayload: actionPayload ?? this.actionPayload,
      readAt: readAt ?? this.readAt,
      createdAt: createdAt ?? this.createdAt,
      affiliate: affiliate ?? this.affiliate,
    );
  }
}
