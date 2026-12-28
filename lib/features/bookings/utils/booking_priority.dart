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

/// Precomputes priority and parsed `end_at` once per item (O(n) parses instead of O(n log n)).
List<Map<String, dynamic>> sortBookingsByPriority(
  List<Map<String, dynamic>> bookings,
  DateTime now,
) {
  final keyed = bookings.map((b) {
    final endAt = DateFormatter.parseLocal(b['end_at']);
    final status = (b['status'] ?? '').toString().toLowerCase();
    int prio;
    if (status == 'returned' || status == 'completed') {
      prio = 5;
    } else if (status == 'no_show' || status == 'expired') {
      prio = 6;
    } else if (status == 'cancelled' || status == 'canceled') {
      prio = 7;
    } else if (status == 'pending' ||
        status == 'confirmed' ||
        status == 'waiting_handover' ||
        status == 'late_pickup' ||
        status == 'booked' ||
        status == 'reserved') {
      prio = 3;
    } else if (endAt != null && endAt.isBefore(now)) {
      prio = 1;
    } else if (endAt != null &&
        endAt.year == now.year &&
        endAt.month == now.month &&
        endAt.day == now.day) {
      prio = 2;
    } else if (status == 'rented' || status == 'active') {
      prio = 4;
    } else {
      prio = 8;
    }
    return (
      booking: b,
      prio: prio,
      endAt: endAt,
      id: int.tryParse(b['id']?.toString() ?? '0') ?? 0,
    );
  }).toList();

  keyed.sort((a, b) {
    if (a.prio != b.prio) return a.prio.compareTo(b.prio);
    if (a.endAt != null && b.endAt != null) {
      return a.endAt!.compareTo(b.endAt!);
    }
    return b.id.compareTo(a.id);
  });
  return keyed.map((e) => e.booking).toList();
}
