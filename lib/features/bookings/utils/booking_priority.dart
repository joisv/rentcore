import '../../../core/utils/date_formatter.dart';

/// Priority bucket for sorting operational rental queues:
/// 1: Overdue active, 2: Due today, 3: Awaiting handover/booking,
/// 4: Regular active, 5: Returned/completed, 6: No-show/expired, 7: Cancelled, 8: Other.
int getBookingPriority(Map<String, dynamic> booking, DateTime now) {
  final status = (booking['status'] ?? '').toString().toLowerCase();
  if (status == 'returned' || status == 'completed') return 5;
  if (status == 'no_show' || status == 'expired') return 6;
  if (status == 'cancelled' || status == 'canceled') return 7;

  if (status == 'pending' ||
      status == 'confirmed' ||
      status == 'waiting_handover' ||
      status == 'late_pickup' ||
      status == 'booked' ||
      status == 'reserved') {
    return 3;
  }

  final endAt = DateFormatter.parseLocal(booking['end_at']);
  if (endAt != null && endAt.isBefore(now)) {
    return 1;
  }
  if (endAt != null &&
      endAt.year == now.year &&
      endAt.month == now.month &&
      endAt.day == now.day) {
    return 2;
  }
  if (status == 'rented' || status == 'active') {
    return 4;
  }
  return 8;
}

/// Action-priority comparator shared by the Home queue and Bookings list.
int bookingPriorityComparator(
  Map<String, dynamic> a,
  Map<String, dynamic> b,
  DateTime now,
) {
  final prioA = getBookingPriority(a, now);
  final prioB = getBookingPriority(b, now);
  if (prioA != prioB) {
    return prioA.compareTo(prioB);
  }
  final endA = DateFormatter.parseLocal(a['end_at']);
  final endB = DateFormatter.parseLocal(b['end_at']);
  if (endA != null && endB != null) {
    return endA.compareTo(endB);
  }
  final idA = int.tryParse(a['id']?.toString() ?? '0') ?? 0;
  final idB = int.tryParse(b['id']?.toString() ?? '0') ?? 0;
  return idB.compareTo(idA);
}
