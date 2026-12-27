import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sk_live/core/providers/agency_ranking_provider.dart';
import 'package:sk_live/core/providers/gift_provider.dart';
import 'package:sk_live/core/providers/home_ranking_podium_config_provider.dart';
import 'package:sk_live/core/services/home_ranking_podium_cache_service.dart';

class RankingPodiumEntry {
  const RankingPodiumEntry({
    required this.id,
    required this.title,
    this.avatarUrl,
    this.frameUrl,
    this.badgeUrl,
    required this.rank,
  });

  final String id;
  final String title;
  final String? avatarUrl;
  final String? frameUrl;
  final String? badgeUrl;
  final int rank;

  static RankingPodiumEntry fromGift(GiftRankingModel m) => RankingPodiumEntry(
    id: m.userId,
    title: m.username,
    avatarUrl: m.avatarUrl,
    frameUrl: m.rankFrame,
    badgeUrl: m.rankBadge,
    rank: m.rank,
  );

  static RankingPodiumEntry fromAgency(AgencyRankingModel m) =>
      RankingPodiumEntry(
        id: m.agencyId,
        title: m.name,
        avatarUrl: m.avatarUrl,
        frameUrl: m.rankFrame,
        badgeUrl: m.rankBadge,
        rank: m.rank,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'avatarUrl': avatarUrl,
    'frameUrl': frameUrl,
    'badgeUrl': badgeUrl,
    'rank': rank,
  };

  static RankingPodiumEntry? fromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString() ?? '';
    if (id.isEmpty) return null;
    return RankingPodiumEntry(
      id: id,
      title: json['title']?.toString() ?? '',
      avatarUrl: json['avatarUrl']?.toString(),
      frameUrl: json['frameUrl']?.toString(),
      badgeUrl: json['badgeUrl']?.toString(),
      rank: (json['rank'] as num?)?.toInt() ?? 0,
    );
  }
}

class RankingPodiumSlideData {
  const RankingPodiumSlideData({required this.category, required this.top3});

  final RankingPodiumCategory category;
  final List<RankingPodiumEntry> top3;

  Map<String, dynamic> toJson() => {
    'category': category.name,
    'top3': top3.map((entry) => entry.toJson()).toList(),
  };

  static RankingPodiumSlideData? fromJson(Map<String, dynamic> json) {
    RankingPodiumCategory? category;
    for (final value in RankingPodiumCategory.values) {
      if (value.name == json['category']?.toString()) {
        category = value;
        break;
      }
    }
    if (category == null) return null;
    final raw = json['top3'];
    final top3 = <RankingPodiumEntry>[];
    if (raw is List) {
      for (final item in raw) {
        if (item is! Map) continue;
        final entry = RankingPodiumEntry.fromJson(
          Map<String, dynamic>.from(item),
        );
        if (entry != null) top3.add(entry);
      }
    }
    return RankingPodiumSlideData(category: category, top3: top3);
  }
}

class RankingPodiumSlidesNotifier
    extends AsyncNotifier<List<RankingPodiumSlideData>> {
  bool _refreshing = false;
  bool _ready = false;

  @override
  Future<List<RankingPodiumSlideData>> build() async {
    ref.keepAlive();
    _ready = false;
    ref.listen(rankingsProvider(('Room', 'Day')), (_, next) {
      if (_ready && next.hasValue) unawaited(_refreshFromNetwork());
    });
    ref.listen(rankingsProvider(('Charm', 'Day')), (_, next) {
      if (_ready && next.hasValue) unawaited(_refreshFromNetwork());
    });
    ref.listen(rankingsProvider(('Gift', 'Day')), (_, next) {
      if (_ready && next.hasValue) unawaited(_refreshFromNetwork());
    });
    ref.listen(agencyRankingsProvider('Day'), (_, next) {
      if (_ready && next.hasValue) unawaited(_refreshFromNetwork());
    });

    final cached = await _readCache();
    if (cached != null && cached.any((slide) => slide.top3.isNotEmpty)) {
      _ready = true;
      unawaited(_refreshFromNetwork());
      return cached;
    }
    final fresh = await _fetchNetwork();
    _ready = true;
    return fresh;
  }

  Future<void> _refreshFromNetwork() async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final fresh = await _fetchNetwork();
      if (fresh.any((slide) => slide.top3.isNotEmpty)) {
        state = AsyncData(fresh);
      }
    } catch (e) {
      debugPrint('[RankingPodium] refresh failed: $e');
    } finally {
      _refreshing = false;
    }
  }

  Future<List<RankingPodiumSlideData>> _fetchNetwork() async {
    const period = 'Day';
    final loaded = await Future.wait<Object>([
      ref.read(rankingsProvider(('Room', period)).future),
      ref.read(agencyRankingsProvider(period).future),
      ref.read(rankingsProvider(('Charm', period)).future),
      ref.read(rankingsProvider(('Gift', period)).future),
    ]);

    final room = loaded[0] as List<GiftRankingModel>;
    final agency = loaded[1] as List<AgencyRankingModel>;
    final charm = loaded[2] as List<GiftRankingModel>;
    final wealth = loaded[3] as List<GiftRankingModel>;

    List<RankingPodiumEntry> top3FromGift(List<GiftRankingModel> list) =>
        list.take(3).map(RankingPodiumEntry.fromGift).toList();

    List<RankingPodiumEntry> top3FromAgency(List<AgencyRankingModel> list) =>
        list.take(3).map(RankingPodiumEntry.fromAgency).toList();

    final slides = [
      RankingPodiumSlideData(
        category: RankingPodiumCategory.room,
        top3: top3FromGift(room),
      ),
      RankingPodiumSlideData(
        category: RankingPodiumCategory.agency,
        top3: top3FromAgency(agency),
      ),
      RankingPodiumSlideData(
        category: RankingPodiumCategory.charm,
        top3: top3FromGift(charm),
      ),
      RankingPodiumSlideData(
        category: RankingPodiumCategory.wealth,
        top3: top3FromGift(wealth),
      ),
    ];
    if (slides.any((slide) => slide.top3.isNotEmpty)) {
      unawaited(
        HomeRankingPodiumCacheService.saveSlides(
          slides.map((slide) => slide.toJson()).toList(),
        ),
      );
    }
    return slides;
  }

  Future<List<RankingPodiumSlideData>?> _readCache() async {
    final raw = await HomeRankingPodiumCacheService.loadSlides();
    if (raw == null || raw.isEmpty) return null;
    final slides = <RankingPodiumSlideData>[];
    for (final item in raw) {
      final slide = RankingPodiumSlideData.fromJson(item);
      if (slide != null) slides.add(slide);
    }
    return slides.isEmpty ? null : slides;
  }
}

final rankingPodiumSlidesProvider =
    AsyncNotifierProvider<
      RankingPodiumSlidesNotifier,
      List<RankingPodiumSlideData>
    >(RankingPodiumSlidesNotifier.new);
