Map<String, dynamic> completeMobileReview(
  Map<String, dynamic> payload,
  DateTime now,
) {
  final count = ((payload['reviewCount'] as num?)?.toInt() ?? 0) + 1;
  const intervals = [1, 2, 4, 7, 15, 30];
  final days = count < intervals.length ? intervals[count] : 30;
  return {
    ...payload,
    'reviewCount': count,
    'lastReviewedAt': now.toUtc().toIso8601String(),
    'nextReviewAt': now.add(Duration(days: days)).toUtc().toIso8601String(),
  };
}
