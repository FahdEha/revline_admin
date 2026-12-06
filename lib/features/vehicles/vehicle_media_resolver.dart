import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// Requested image size tier for AllBrands catalog assets.
enum VehicleImageSize {
  thumb,
  medium,
  full,
}

/// Resolved media descriptors for an [AppVehicle] (brand/model/year).
@immutable
class ResolvedVehicleMedia {
  const ResolvedVehicleMedia({
    required this.normalizedBrand,
    required this.normalizedModel,
    this.imageUrl,
    this.matchedCatalogModel,
    this.logoSvgUrl,
    this.logoFallbackAsset = 'assets/images/car_logo.jpg',
    this.imageFallbackAsset = 'assets/images/car_model.png',
    this.fromCache = false,
  });

  final String normalizedBrand;
  final String normalizedModel;
  final String? imageUrl;
  final String? matchedCatalogModel;
  final String? logoSvgUrl;
  final String logoFallbackAsset;
  final String imageFallbackAsset;
  final bool fromCache;

  bool get hasRemoteImage => imageUrl != null && imageUrl!.trim().isNotEmpty;
  bool get hasRemoteLogo => logoSvgUrl != null && logoSvgUrl!.trim().isNotEmpty;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ResolvedVehicleMedia &&
        other.normalizedBrand == normalizedBrand &&
        other.normalizedModel == normalizedModel &&
        other.imageUrl == imageUrl &&
        other.matchedCatalogModel == matchedCatalogModel &&
        other.logoSvgUrl == logoSvgUrl &&
        other.logoFallbackAsset == logoFallbackAsset &&
        other.imageFallbackAsset == imageFallbackAsset;
  }

  @override
  int get hashCode => Object.hash(
    normalizedBrand,
    normalizedModel,
    imageUrl,
    matchedCatalogModel,
    logoSvgUrl,
    logoFallbackAsset,
    imageFallbackAsset,
  );
}

class _CatalogBrandEntry {
  const _CatalogBrandEntry({
    required this.slug,
    required this.aliases,
    required this.models,
    required this.sizes,
  });

  final String slug;
  final Set<String> aliases;
  final List<_CatalogModelEntry> models;
  final Set<String> sizes;
}

class _CatalogModelEntry {
  const _CatalogModelEntry({
    required this.slug,
    required this.aliases,
    this.minYear,
    this.maxYear,
    this.imageUrlsBySize = const <String, String>{},
  });

  final String slug;
  final Set<String> aliases;
  final int? minYear;
  final int? maxYear;
  final Map<String, String> imageUrlsBySize;
}

/// Free-only resolver for AllBrands vehicle illustrations and Simple Icons SVGs.
///
/// - Uses only free public resources (AllBrands catalog, Wikipedia page images & Simple Icons).
/// - Every image URL is either listed by a catalog/API or verified to exist before use.
/// - Caches catalog data and per-vehicle resolutions in memory + SharedPreferences.
class VehicleMediaResolver {
  VehicleMediaResolver._({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client();

  static final VehicleMediaResolver instance = VehicleMediaResolver._();

  static const String catalogUrl =
      'https://dobbygl.github.io/allbrands-api/v1/catalog.json';
  static const String _imagesBaseUrl =
      'https://dobbygl.github.io/allbrands-api/v1/images';
  static const String _prefsCatalogKey = 'revline_allbrands_catalog_v1';
  static const String _prefsCatalogTsKey = 'revline_allbrands_catalog_ts_v1';
  static const String _prefsResolvedPrefix = 'revline_vehicle_media_v2:';
  static const Duration _catalogTtl = Duration(hours: 24);
  static const Duration _catalogRetryBackoff = Duration(minutes: 5);
  static const Duration _positiveTtl = Duration(days: 30);
  static const Duration _negativeTtl = Duration(minutes: 10);
  static const Duration _failedImageTtl = Duration(minutes: 5);

  final http.Client _httpClient;

  List<_CatalogBrandEntry>? _catalogBrands;
  DateTime? _catalogLoadedAt;
  DateTime? _catalogLastFailureAt;
  Future<void>? _inflightCatalogLoad;

  final Map<String, ResolvedVehicleMedia> _memoryCache =
  <String, ResolvedVehicleMedia>{};
  final Map<String, Future<ResolvedVehicleMedia>> _inflightResolutions =
  <String, Future<ResolvedVehicleMedia>>{};
  final Map<String, DateTime> _failedImageAt = <String, DateTime>{};
  final Map<String, DateTime> _negativeUntil = <String, DateTime>{};
  final Set<String> _verifiedUrls = <String>{};
  final Set<String> _failedLogoUrls = <String>{};

  /// Brand display/canonical name -> Simple Icons slug.
  static const Map<String, String> _simpleIconSlugs = <String, String>{
    'bmw': 'bmw',
    'mercedes-benz': 'mercedes',
    'volkswagen': 'volkswagen',
    'land rover': 'landrover',
    'chevrolet': 'chevrolet',
    'toyota': 'toyota',
    'honda': 'honda',
    'nissan': 'nissan',
    'audi': 'audi',
    'porsche': 'porsche',
    'ford': 'ford',
    'hyundai': 'hyundai',
    'kia': 'kia',
    'renault': 'renault',
    'peugeot': 'peugeot',
    'skoda': 'skoda',
    'mazda': 'mazda',
    'subaru': 'subaru',
    'lexus': 'lexus',
    'jeep': 'jeep',
    'fiat': 'fiat',
    'volvo': 'volvo',
    'tesla': 'tesla',
    'mitsubishi': 'mitsubishi',
    'suzuki': 'suzuki',
    'ferrari': 'ferrari',
    'lamborghini': 'lamborghini',
    'maserati': 'maserati',
    'alfa romeo': 'alfaromeo',
    'aston martin': 'astonmartin',
    'bentley': 'bentley',
    'bugatti': 'bugatti',
    'cadillac': 'cadillac',
    'chrysler': 'chrysler',
    'citroen': 'citroen',
    'dacia': 'dacia',
    'dodge': 'dodge',
    'gmc': 'gmc',
    'infiniti': 'infiniti',
    'jaguar': 'jaguar',
    'mini': 'mini',
    'seat': 'seat',
    'opel': 'opel',
    'rivian': 'rivian',
    'lucid': 'lucid',
  };

  /// Alias / variant -> canonical manufacturer name.
  static const Map<String, String> _brandAliases = <String, String>{
    'bmw': 'BMW',
    'b m w': 'BMW',
    'b.m.w.': 'BMW',
    'b.m.w': 'BMW',
    'bmw motorrad': 'BMW',
    'mercedes-benz': 'Mercedes-Benz',
    'mercedes benz': 'Mercedes-Benz',
    'mercedes': 'Mercedes-Benz',
    'mb': 'Mercedes-Benz',
    'amg': 'Mercedes-Benz',
    'mercedes amg': 'Mercedes-Benz',
    'volkswagen': 'Volkswagen',
    'vw': 'Volkswagen',
    'volks wagen': 'Volkswagen',
    'land rover': 'Land Rover',
    'range rover': 'Land Rover',
    'landrover': 'Land Rover',
    'rangerover': 'Land Rover',
    'chevrolet': 'Chevrolet',
    'chevy': 'Chevrolet',
    'toyota': 'Toyota',
    'honda': 'Honda',
    'nissan': 'Nissan',
    'audi': 'Audi',
    'porsche': 'Porsche',
    'ford': 'Ford',
    'hyundai': 'Hyundai',
    'kia': 'Kia',
    'renault': 'Renault',
    'peugeot': 'Peugeot',
    'skoda': 'Skoda',
    'škoda': 'Skoda',
    'mazda': 'Mazda',
    'subaru': 'Subaru',
    'lexus': 'Lexus',
    'jeep': 'Jeep',
    'fiat': 'Fiat',
    'volvo': 'Volvo',
    'tesla': 'Tesla',
    'mitsubishi': 'Mitsubishi',
    'suzuki': 'Suzuki',
    'ferrari': 'Ferrari',
    'lamborghini': 'Lamborghini',
    'maserati': 'Maserati',
    'alfa romeo': 'Alfa Romeo',
    'aston martin': 'Aston Martin',
    'bentley': 'Bentley',
    'bugatti': 'Bugatti',
    'cadillac': 'Cadillac',
    'chrysler': 'Chrysler',
    'citroen': 'Citroen',
    'citroën': 'Citroen',
    'dacia': 'Dacia',
    'dodge': 'Dodge',
    'gmc': 'GMC',
    'infiniti': 'Infiniti',
    'jaguar': 'Jaguar',
    'mini': 'MINI',
    'seat': 'SEAT',
    'opel': 'Opel',
    'rivian': 'Rivian',
    'lucid': 'Lucid',
  };

  /// Common trim/engine/generation mappings per normalized brand (lowercase).
  static const Map<String, Map<String, String>> _modelFamilyMappings =
  <String, Map<String, String>>{
    'bmw': <String, String>{
      '316i': '3-series',
      '318i': '3-series',
      '320i': '3-series',
      '320d': '3-series',
      '325i': '3-series',
      '328i': '3-series',
      '330i': '3-series',
      '330e': '3-series',
      '340i': '3-series',
      'm340i': '3-series',
      '3 series': '3-series',
      '520i': '5-series',
      '520d': '5-series',
      '525i': '5-series',
      '528i': '5-series',
      '530i': '5-series',
      '530e': '5-series',
      '540i': '5-series',
      'm550i': '5-series',
      '5 series': '5-series',
      '730i': '7-series',
      '740i': '7-series',
      '750i': '7-series',
      '7 series': '7-series',
      '116i': '1-series',
      '118i': '1-series',
      '120i': '1-series',
      'm135i': '1-series',
      '1 series': '1-series',
      '218i': '2-series',
      '220i': '2-series',
      'm235i': '2-series',
      '2 series': '2-series',
      '420i': '4-series',
      '430i': '4-series',
      'm440i': '4-series',
      '4 series': '4-series',
      'x1 sdrive18i': 'x1',
      'x1 sdrive20i': 'x1',
      'x1 xdrive25e': 'x1',
      'x3 sdrive20i': 'x3',
      'x3 xdrive30i': 'x3',
      'x3 m40i': 'x3',
      'x5 xdrive40i': 'x5',
      'x5 xdrive45e': 'x5',
      'x5 m50i': 'x5',
    },
    'mercedes-benz': <String, String>{
      'c180': 'c-class',
      'c200': 'c-class',
      'c250': 'c-class',
      'c300': 'c-class',
      'c43': 'c-class',
      'c63': 'c-class',
      'c class': 'c-class',
      'e180': 'e-class',
      'e200': 'e-class',
      'e250': 'e-class',
      'e300': 'e-class',
      'e350': 'e-class',
      'e400': 'e-class',
      'e53': 'e-class',
      'e class': 'e-class',
      'a180': 'a-class',
      'a200': 'a-class',
      'a250': 'a-class',
      'a35': 'a-class',
      'a class': 'a-class',
      's350': 's-class',
      's400': 's-class',
      's450': 's-class',
      's500': 's-class',
      's580': 's-class',
      's class': 's-class',
      'gla200': 'gla',
      'gla250': 'gla',
      'glb200': 'glb',
      'glb250': 'glb',
      'glc200': 'glc',
      'glc250': 'glc',
      'glc300': 'glc',
      'gle350': 'gle',
      'gle450': 'gle',
    },
    'audi': <String, String>{
      'a3 sportback': 'a3',
      'a3 sedan': 'a3',
      's3': 'a3',
      'rs3': 'a3',
      'a4 avant': 'a4',
      'a4 allroad': 'a4',
      's4': 'a4',
      'rs4': 'a4',
      'a5 sportback': 'a5',
      'a5 coupe': 'a5',
      's5': 'a5',
      'rs5': 'a5',
      'a6 avant': 'a6',
      's6': 'a6',
      'rs6': 'a6',
      'q2': 'q2',
      'q3': 'q3',
      'q3 sportback': 'q3',
      'q5': 'q5',
      'q5 sportback': 'q5',
      'sq5': 'q5',
      'q7': 'q7',
      'sq7': 'q7',
      'q8': 'q8',
      'rsq8': 'q8',
    },
    'volkswagen': <String, String>{
      'golf gti': 'golf',
      'golf r': 'golf',
      'golf gtd': 'golf',
      'golf variant': 'golf',
      'vw golf': 'golf',
      'polo gti': 'polo',
      'passat variant': 'passat',
      'tiguan allspace': 'tiguan',
      't-roc': 't-roc',
      't-cross': 't-cross',
    },
    'toyota': <String, String>{
      'corolla cross': 'corolla-cross',
      'corolla hybrid': 'corolla',
      'corolla altis': 'corolla',
      'camry hybrid': 'camry',
      'rav4 hybrid': 'rav4',
      'land cruiser prado': 'land-cruiser',
      'prado': 'land-cruiser',
      'yaris cross': 'yaris-cross',
      'yaris gr': 'yaris',
    },
    'honda': <String, String>{
      'civic type r': 'civic',
      'civic sedan': 'civic',
      'civic hatchback': 'civic',
      'cr-v hybrid': 'cr-v',
      'hr-v': 'hr-v',
    },
    'nissan': <String, String>{
      'qashqai': 'qashqai',
      'x-trail': 'x-trail',
      'juke': 'juke',
      'sunny': 'sunny',
    },
    'hyundai': <String, String>{
      'elantra': 'elantra',
      'tucson': 'tucson',
      'santa fe': 'santa-fe',
      'accent': 'accent',
      'kona': 'kona',
      'ioniq 5': 'ioniq-5',
      'ioniq 6': 'ioniq-6',
    },
    'kia': <String, String>{
      'sportage': 'sportage',
      'cerato': 'cerato',
      'forte': 'cerato',
      'k5': 'k5',
      'sorento': 'sorento',
      'seltos': 'seltos',
      'ev6': 'ev6',
    },
    'land rover': <String, String>{
      'range rover': 'range-rover',
      'range rover sport': 'range-rover-sport',
      'range rover velar': 'range-rover-velar',
      'range rover evoque': 'range-rover-evoque',
      'defender 90': 'defender',
      'defender 110': 'defender',
      'defender 130': 'defender',
      'discovery sport': 'discovery-sport',
    },
  };

  // ---------------------------------------------------------------------------
  // Text normalisation helpers
  // ---------------------------------------------------------------------------

  /// Lower-cases and folds Turkish / accented characters so that
  /// `İ`, `ı`, `Škoda`, `Citroën` etc. compare correctly.
  static String _fold(String input) {
    const map = <String, String>{
      'ı': 'i', 'İ': 'i', 'ş': 's', 'Ş': 's', 'ğ': 'g', 'Ğ': 'g',
      'ç': 'c', 'Ç': 'c', 'ö': 'o', 'Ö': 'o', 'ü': 'u', 'Ü': 'u',
      'é': 'e', 'è': 'e', 'ê': 'e', 'ë': 'e', 'á': 'a', 'à': 'a',
      'â': 'a', 'ä': 'a', 'ó': 'o', 'ô': 'o', 'í': 'i', 'ï': 'i',
      'ú': 'u', 'š': 's', 'ž': 'z', 'č': 'c', 'ř': 'r', 'ñ': 'n',
    };
    final sb = StringBuffer();
    for (final rune in input.runes) {
      final ch = String.fromCharCode(rune);
      sb.write(map[ch] ?? ch);
    }
    return sb.toString().toLowerCase().replaceAll('\u0307', '');
  }

  static String _alnum(String input) =>
      _fold(input).replaceAll(RegExp(r'[^a-z0-9]'), '');

  /// Normalizes raw brand strings (e.g. `VW`, `B.M.W.`, `Mercedes`, `Range Rover`).
  String normalizeBrand(String rawBrand) {
    final cleaned = _fold(rawBrand.trim())
        .replaceAll(RegExp(r'[._]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (cleaned.isEmpty) return '';
    return _brandAliases[cleaned] ?? _titleCaseWords(cleaned);
  }

  /// Normalizes model names into a clean lookup slug (e.g. `320i` -> `3-series`).
  String normalizeModelSlug(String rawModel, {String? normalizedBrand}) {
    final brandKey = (normalizedBrand ?? '').toLowerCase();
    var cleaned = _fold(rawModel.trim())
        .replaceAll(RegExp(r'\([^)]*\)'), ' ')
        .replaceAll(RegExp(r'[^a-z0-9\s\-]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (cleaned.isEmpty) return '';

    final brandMap = _modelFamilyMappings[brandKey];
    if (brandMap != null && brandMap.containsKey(cleaned)) {
      return brandMap[cleaned]!;
    }

    // Strip common drivetrain/trim suffixes when looking up model family.
    cleaned = cleaned
        .replaceAll(
      RegExp(
        r'\b(xdrive|sdrive|4matic|quattro|awd|fwd|rwd|gt|gtx|gti|rs|amg|line|sport|hybrid|phev|ev|blue|tfsi|tsi|tdi)\b',
      ),
      ' ',
    )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    if (brandMap != null && brandMap.containsKey(cleaned)) {
      return brandMap[cleaned]!;
    }

    // Pattern based families for engine-coded names the static map misses.
    if (brandKey == 'bmw') {
      final m = RegExp(r'^m?([1-8])\d{2}[a-z]{0,2}\b').firstMatch(cleaned);
      if (m != null) return '${m.group(1)}-series';
    } else if (brandKey == 'mercedes-benz') {
      final fam = RegExp(r'^(gla|glb|glc|gle|gls|cla|cls)\s?\d{2,3}')
          .firstMatch(cleaned);
      if (fam != null) return fam.group(1)!;
      final cls = RegExp(r'^(a|b|c|e|s)\s?\d{2,3}\b').firstMatch(cleaned);
      if (cls != null) return '${cls.group(1)}-class';
    }

    return cleaned.replaceAll(RegExp(r'[\s_]+'), '-');
  }

  /// Returns a Simple Icons SVG URL for normalized brands when known, or null.
  String? resolveBrandLogoSvgUrl(String rawBrand) {
    final brand = normalizeBrand(rawBrand);
    if (brand.isEmpty) return null;
    final key = brand.toLowerCase();
    final slug = _simpleIconSlugs[key] ??
        _simpleIconSlugs[key.replaceAll(RegExp(r'[^a-z0-9]'), '')];
    if (slug == null || slug.isEmpty) return null;
    final url = 'https://cdn.jsdelivr.net/npm/simple-icons@latest/icons/$slug.svg';
    if (_failedLogoUrls.contains(url)) return null;
    return url;
  }

  // ---------------------------------------------------------------------------
  // Failure bookkeeping
  // ---------------------------------------------------------------------------

  bool _isImageUrlFailed(String? url) {
    if (url == null) return false;
    final at = _failedImageAt[url.trim()];
    if (at == null) return false;
    if (DateTime.now().difference(at) > _failedImageTtl) {
      _failedImageAt.remove(url.trim());
      return false;
    }
    return true;
  }

  /// Marks a remote image URL as failed (temporarily) so the next resolution
  /// skips it and tries the next source instead of showing the static asset.
  void markImageUrlFailed(String? url) {
    if (url == null || url.trim().isEmpty) return;
    final u = url.trim();
    _failedImageAt[u] = DateTime.now();
    _verifiedUrls.remove(u);
    _memoryCache.removeWhere((_, v) => v.imageUrl == u);
  }

  /// Marks a remote SVG logo URL as failed so future builds immediately fall back.
  void markLogoUrlFailed(String? url) {
    if (url != null && url.trim().isNotEmpty) {
      _failedLogoUrls.add(url.trim());
    }
  }

  /// Synchronous best-effort lookup from memory cache (avoids flicker on rebuilds).
  ResolvedVehicleMedia? peekCached({
    required String brand,
    required String model,
    required int year,
    VehicleImageSize size = VehicleImageSize.medium,
  }) {
    final key = _cacheKey(brand: brand, model: model, year: year, size: size);
    final hit = _memoryCache[key];
    if (hit == null) return null;
    return _sanitizeFailedUrls(hit);
  }

  // ---------------------------------------------------------------------------
  // Public resolve
  // ---------------------------------------------------------------------------

  /// Resolves vehicle image URL and brand logo for an existing vehicle's brand/model/year.
  /// Never throws.
  Future<ResolvedVehicleMedia> resolve({
    required String brand,
    required String model,
    required int year,
    VehicleImageSize size = VehicleImageSize.medium,
  }) async {
    final key = _cacheKey(brand: brand, model: model, year: year, size: size);

    final memHit = _memoryCache[key];
    if (memHit != null) {
      final sanitized = _sanitizeFailedUrls(memHit);
      final usable = memHit.hasRemoteImage
          ? sanitized.hasRemoteImage
          : _negativeStillValid(key);
      if (usable) return sanitized;
      _memoryCache.remove(key);
    }

    final inflight = _inflightResolutions[key];
    if (inflight != null) return inflight;

    final future = _resolveInternal(
      cacheKey: key,
      rawBrand: brand,
      rawModel: model,
      year: year,
      size: size,
    ).catchError((Object e, StackTrace st) {
      _log('resolve failed for "$brand $model": $e');
      return ResolvedVehicleMedia(
        normalizedBrand: normalizeBrand(brand),
        normalizedModel: normalizeModelSlug(
          model,
          normalizedBrand: normalizeBrand(brand),
        ),
        logoSvgUrl: resolveBrandLogoSvgUrl(brand),
      );
    });
    _inflightResolutions[key] = future;

    try {
      return await future;
    } finally {
      _inflightResolutions.remove(key);
    }
  }

  bool _negativeStillValid(String key) {
    final until = _negativeUntil[key];
    return until != null && DateTime.now().isBefore(until);
  }

  Future<ResolvedVehicleMedia> _resolveInternal({
    required String cacheKey,
    required String rawBrand,
    required String rawModel,
    required int year,
    required VehicleImageSize size,
  }) async {
    final normalizedBrand = normalizeBrand(rawBrand);
    final normalizedModel = normalizeModelSlug(
      rawModel,
      normalizedBrand: normalizedBrand,
    );
    final logoUrl = resolveBrandLogoSvgUrl(rawBrand);

    ResolvedVehicleMedia build(String? url, String? matched,
        {bool fromCache = false}) {
      return ResolvedVehicleMedia(
        normalizedBrand: normalizedBrand,
        normalizedModel: normalizedModel,
        imageUrl: url,
        matchedCatalogModel: matched,
        logoSvgUrl: logoUrl,
        fromCache: fromCache,
      );
    }

    if (normalizedBrand.isEmpty || normalizedModel.isEmpty) {
      return build(null, null);
    }

    // 1) Fresh positive disk cache (negative results are never persisted).
    final disk = await _readDisk(cacheKey);
    if (disk != null && !_isImageUrlFailed(disk.url)) {
      final r = build(disk.url, disk.matchedModel, fromCache: true);
      _memoryCache[cacheKey] = r;
      return r;
    }

    String? url;
    String? matched;

    // 2) AllBrands catalog (only URLs that really exist are accepted).
    try {
      final c = await _resolveFromCatalog(
        normalizedBrand: normalizedBrand,
        normalizedModel: normalizedModel,
        rawBrand: rawBrand,
        rawModel: rawModel,
        year: year,
        size: size,
      );
      if (c != null) {
        url = c.url;
        matched = c.model;
      }
    } catch (e) {
      _log('catalog lookup failed: $e');
    }

    // 3) Wikipedia / Wikimedia photo of the real model (free, no API key).
    if (url == null) {
      try {
        url = await _resolveFromWikipedia(
          normalizedBrand: normalizedBrand,
          normalizedModel: normalizedModel,
          rawModel: rawModel,
          size: size,
        );
        if (url != null) matched = 'wikipedia';
      } catch (e) {
        _log('wikipedia lookup failed: $e');
      }
    }

    final result = build(url, matched);
    _memoryCache[cacheKey] = result;
    if (url != null) {
      _negativeUntil.remove(cacheKey);
      unawaited(_persistResolved(cacheKey, result));
    } else {
      _negativeUntil[cacheKey] = DateTime.now().add(_negativeTtl);
      _log('no image found for "$rawBrand $rawModel" '
          '(brand=$normalizedBrand, model=$normalizedModel)');
    }
    return result;
  }

  // ---------------------------------------------------------------------------
  // Source 1: AllBrands catalog
  // ---------------------------------------------------------------------------

  Future<({String url, String model})?> _resolveFromCatalog({
    required String normalizedBrand,
    required String normalizedModel,
    required String rawBrand,
    required String rawModel,
    required int year,
    required VehicleImageSize size,
  }) async {
    await _ensureCatalogLoaded();
    final brands = _catalogBrands;
    if (brands == null || brands.isEmpty) return null;

    final brandEntry = _matchBrand(brands, normalizedBrand, rawBrand);
    if (brandEntry == null) {
      _log('catalog: brand "$normalizedBrand" not found');
      return null;
    }

    final modelEntry = _matchModel(
      brandEntry: brandEntry,
      normalizedModel: normalizedModel,
      rawModel: rawModel,
      year: year,
    );
    if (modelEntry == null) {
      _log('catalog: model "$normalizedModel" not found for ${brandEntry.slug}');
      return null;
    }

    final url = _buildImageUrlForModel(
      brandEntry: brandEntry,
      modelEntry: modelEntry,
      requestedSize: size,
    );
    if (_isImageUrlFailed(url)) return null;

    // The catalog may list a model whose file does not exist; verify first.
    if (!await _probeImage(url)) {
      _log('catalog: image missing -> $url');
      return null;
    }
    return (url: url, model: modelEntry.slug);
  }

  // ---------------------------------------------------------------------------
  // Source 2: Wikipedia page image
  // ---------------------------------------------------------------------------

  Future<String?> _resolveFromWikipedia({
    required String normalizedBrand,
    required String normalizedModel,
    required String rawModel,
    required VehicleImageSize size,
  }) async {
    final px = switch (size) {
      VehicleImageSize.thumb => 400,
      VehicleImageSize.medium => 800,
      VehicleImageSize.full => 1200,
    };

    final rawClean = _fold(rawModel)
        .replaceAll(RegExp(r'\([^)]*\)'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final family = normalizedModel.replaceAll('-', ' ');

    final queries = <String>[];
    void addQuery(String q) {
      final t = q.trim();
      if (t.isNotEmpty && !queries.contains(t)) queries.add(t);
    }

    addQuery('$normalizedBrand $family');
    addQuery('$normalizedBrand $rawClean');

    final brandTokens = _fold(normalizedBrand)
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.length >= 3)
        .toList();
    final modelTokens = family
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.isNotEmpty)
        .toList();

    const badImageWords = <String>[
      'logo', 'badge', 'emblem', 'icon', 'diagram', 'map', 'flag',
      'signature', 'engine', 'interior', 'dashboard',
    ];

    for (final q in queries) {
      final uri = Uri.https('en.wikipedia.org', '/w/api.php', <String, String>{
        'action': 'query',
        'format': 'json',
        'formatversion': '2',
        'generator': 'search',
        'gsrsearch': q,
        'gsrnamespace': '0',
        'gsrlimit': '8',
        'prop': 'pageimages',
        'piprop': 'thumbnail',
        'pithumbsize': '$px',
        'origin': '*',
      });

      final resp = await _httpClient
          .get(uri, headers: _requestHeaders)
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) {
        _log('wikipedia HTTP ${resp.statusCode} for "$q"');
        continue;
      }

      final decoded = jsonDecode(resp.body);
      final query = decoded is Map ? decoded['query'] : null;
      final pagesRaw = query is Map ? query['pages'] : null;
      final pages = <Map<String, dynamic>>[];
      if (pagesRaw is List) {
        for (final p in pagesRaw) {
          if (p is Map) pages.add(Map<String, dynamic>.from(p));
        }
      } else if (pagesRaw is Map) {
        for (final p in pagesRaw.values) {
          if (p is Map) pages.add(Map<String, dynamic>.from(p));
        }
      }

      String? bestUrl;
      var bestScore = -1;
      var bestIndex = 1 << 30;

      for (final p in pages) {
        final title = (p['title'] ?? '').toString();
        final titleFold = _fold(title);
        if (titleFold.startsWith('list of') ||
            titleFold.contains('disambiguation')) {
          continue;
        }
        final thumb = p['thumbnail'];
        final src = thumb is Map ? thumb['source']?.toString() : null;
        if (src == null || src.isEmpty) continue;
        final srcFold = src.toLowerCase();
        if (badImageWords.any(srcFold.contains)) continue;
        if (_isImageUrlFailed(src)) continue;

        final brandOk = brandTokens.isEmpty ||
            brandTokens.any((t) => titleFold.contains(t));
        if (!brandOk) continue;

        var score = 0;
        for (final t in modelTokens) {
          if (RegExp('(^|[^a-z0-9])${RegExp.escape(t)}([^a-z0-9]|\$)')
              .hasMatch(titleFold)) {
            score += 2;
          } else if (titleFold.contains(t)) {
            score += 1;
          }
        }
        final index = (p['index'] is int) ? p['index'] as int : 999;
        // A page matching none of the model tokens is only acceptable when it
        // is the top search hit (e.g. "Fiat Egea" -> article "Fiat Tipo").
        if (modelTokens.isNotEmpty && score == 0 && index != 1) continue;

        if (score > bestScore || (score == bestScore && index < bestIndex)) {
          bestScore = score;
          bestIndex = index;
          bestUrl = src;
        }
      }

      if (bestUrl != null) return bestUrl;
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // HTTP helpers
  // ---------------------------------------------------------------------------

  Map<String, String> get _requestHeaders => kIsWeb
      ? const <String, String>{}
      : const <String, String>{'User-Agent': 'RevlineApp/1.0'};

  /// Checks that [url] really serves an image (HEAD, then a 1-byte GET).
  Future<bool> _probeImage(String url) async {
    if (_verifiedUrls.contains(url)) return true;
    try {
      final uri = Uri.parse(url);
      var resp = await _httpClient
          .head(uri, headers: _requestHeaders)
          .timeout(const Duration(seconds: 6));
      if (resp.statusCode == 405 || resp.statusCode == 403) {
        resp = await _httpClient.get(uri, headers: <String, String>{
          ..._requestHeaders,
          'Range': 'bytes=0-0',
        }).timeout(const Duration(seconds: 6));
      }
      final type = (resp.headers['content-type'] ?? '').toLowerCase();
      final ok = (resp.statusCode == 200 || resp.statusCode == 206) &&
          type.startsWith('image/');
      if (ok) {
        _verifiedUrls.add(url);
      } else if (resp.statusCode == 404 || resp.statusCode == 410) {
        _failedImageAt[url] = DateTime.now();
      }
      return ok;
    } catch (e) {
      _log('probe failed for $url: $e');
      return false;
    }
  }

  // ---------------------------------------------------------------------------
  // Catalog loading / parsing
  // ---------------------------------------------------------------------------

  Future<void> _ensureCatalogLoaded() async {
    final now = DateTime.now();
    if (_catalogBrands != null &&
        _catalogLoadedAt != null &&
        now.difference(_catalogLoadedAt!) < _catalogTtl) {
      return;
    }

    // Do not hammer a dead endpoint (each vehicle used to wait 8s again).
    if (_catalogLastFailureAt != null &&
        now.difference(_catalogLastFailureAt!) < _catalogRetryBackoff) {
      return;
    }

    if (_inflightCatalogLoad != null) {
      return _inflightCatalogLoad;
    }

    _inflightCatalogLoad = _loadCatalogWithCacheFallback();
    try {
      await _inflightCatalogLoad;
    } finally {
      _inflightCatalogLoad = null;
    }
  }

  Future<void> _loadCatalogWithCacheFallback() async {
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {
      prefs = null;
    }

    // Hydrate from persisted catalog if available so offline mode works immediately.
    if (_catalogBrands == null && prefs != null) {
      final cachedCatalog = prefs.getString(_prefsCatalogKey);
      if (cachedCatalog != null && cachedCatalog.isNotEmpty) {
        try {
          final parsed = _parseCatalog(jsonDecode(cachedCatalog));
          if (parsed.isNotEmpty) {
            _catalogBrands = parsed;
            final tsMs = prefs.getInt(_prefsCatalogTsKey);
            if (tsMs != null) {
              _catalogLoadedAt = DateTime.fromMillisecondsSinceEpoch(tsMs);
            }
          }
        } catch (_) {
          // Corrupt cache entry ignored.
        }
      }
    }

    // A fresh persisted catalog needs no network round-trip.
    if (_catalogBrands != null &&
        _catalogLoadedAt != null &&
        DateTime.now().difference(_catalogLoadedAt!) < _catalogTtl) {
      return;
    }

    try {
      final resp = await _httpClient
          .get(Uri.parse(catalogUrl), headers: _requestHeaders)
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode == 200 && resp.body.isNotEmpty) {
        final parsed = _parseCatalog(jsonDecode(resp.body));
        if (parsed.isNotEmpty) {
          _catalogBrands = parsed;
          _catalogLoadedAt = DateTime.now();
          _catalogLastFailureAt = null;
          _log('catalog loaded: ${parsed.length} brands, '
              '${parsed.fold<int>(0, (a, b) => a + b.models.length)} models');
          await prefs?.setString(_prefsCatalogKey, resp.body);
          await prefs?.setInt(
            _prefsCatalogTsKey,
            _catalogLoadedAt!.millisecondsSinceEpoch,
          );
          return;
        }
        _log('catalog: HTTP 200 but no brands could be parsed');
      } else {
        _log('catalog: HTTP ${resp.statusCode} for $catalogUrl');
      }
    } catch (e) {
      _log('catalog: request failed: $e');
    }
    _catalogLastFailureAt = DateTime.now();
  }

  /// Turns a list OR a `{slug: {...}}` map into a uniform list of maps.
  static List<Map<String, dynamic>> _entries(Object? raw) {
    final out = <Map<String, dynamic>>[];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map) {
          out.add(Map<String, dynamic>.from(e));
        } else if (e is String && e.trim().isNotEmpty) {
          out.add(<String, dynamic>{'slug': e});
        }
      }
    } else if (raw is Map) {
      raw.forEach((k, v) {
        if (v is Map) {
          final m = Map<String, dynamic>.from(v);
          m.putIfAbsent('slug', () => k.toString());
          out.add(m);
        } else if (v is List) {
          out.add(<String, dynamic>{'slug': k.toString(), 'models': v});
        }
      });
    }
    return out;
  }

  static String _slugify(Object? v) => _fold(v?.toString().trim() ?? '')
      .replaceAll(RegExp(r'[^a-z0-9\-\s]'), '')
      .replaceAll(RegExp(r'\s+'), '-');

  List<_CatalogBrandEntry> _parseCatalog(Object? raw) {
    Object? rawBrands;
    if (raw is List) {
      rawBrands = raw;
    } else if (raw is Map) {
      rawBrands = raw['brands'] ??
          raw['makes'] ??
          raw['manufacturers'] ??
          raw['data'] ??
          raw['items'];
      // Root itself may be a { "bmw": {...models...}, ... } map.
      rawBrands ??= raw;
    }

    final out = <_CatalogBrandEntry>[];
    for (final item in _entries(rawBrands)) {
      final slug = _slugify(item['slug'] ?? item['id'] ?? item['name']);
      if (slug.isEmpty) continue;

      final aliases = <String>{
        slug,
        slug.replaceAll('-', ' '),
        _alnum(slug),
        normalizeBrand(slug).toLowerCase(),
      };
      if (item['name'] is String) {
        final n = _fold((item['name'] as String).trim());
        if (n.isNotEmpty) {
          aliases.add(n);
          aliases.add(_alnum(n));
          aliases.add(normalizeBrand(n).toLowerCase());
        }
      }
      if (item['aliases'] is List) {
        for (final a in item['aliases'] as List) {
          if (a != null && a.toString().trim().isNotEmpty) {
            aliases.add(_fold(a.toString().trim()));
            aliases.add(_alnum(a.toString()));
          }
        }
      }

      final sizes = <String>{};
      if (item['sizes'] is List) {
        for (final s in item['sizes'] as List) {
          if (s != null) sizes.add(s.toString().trim().toLowerCase());
        }
      }
      if (sizes.isEmpty) {
        sizes.addAll(const <String>{'thumb', 'medium', 'full'});
      }

      final models = <_CatalogModelEntry>[];
      final rawModels = item['models'] ?? item['vehicles'];
      for (final m in _entries(rawModels)) {
        final mSlug = _slugify(m['slug'] ?? m['id'] ?? m['name']);
        if (mSlug.isEmpty) continue;

        final mAliases = <String>{
          mSlug,
          mSlug.replaceAll('-', ' '),
          _alnum(mSlug),
        };
        if (m['name'] is String) {
          final n = _fold((m['name'] as String).trim());
          mAliases.add(n);
          mAliases.add(_alnum(n));
        }
        if (m['aliases'] is List) {
          for (final ma in m['aliases'] as List) {
            if (ma != null && ma.toString().trim().isNotEmpty) {
              mAliases.add(_fold(ma.toString().trim()));
              mAliases.add(_alnum(ma.toString()));
            }
          }
        }

        final years = m['years'];
        int? minYear;
        int? maxYear;
        if (years is Map) {
          minYear = _asInt(years['from'] ?? years['min'] ?? years['start']);
          maxYear = _asInt(years['to'] ?? years['max'] ?? years['end']);
        } else if (years is List && years.isNotEmpty) {
          final parsedYears = years.map(_asInt).whereType<int>().toList()
            ..sort();
          if (parsedYears.isNotEmpty) {
            minYear = parsedYears.first;
            maxYear = parsedYears.last;
          }
        }
        minYear ??= _asInt(m['yearFrom'] ?? m['minYear'] ?? m['startYear']);
        maxYear ??= _asInt(m['yearTo'] ?? m['maxYear'] ?? m['endYear']);

        final urlsBySize = <String, String>{};
        final rawImages = m['images'] ?? m['urls'] ?? m['image'] ?? m['url'];
        if (rawImages is Map) {
          for (final entry in rawImages.entries) {
            final val = entry.value?.toString().trim();
            if (val != null && val.isNotEmpty) {
              urlsBySize[entry.key.toString().trim().toLowerCase()] =
                  _normalizeUrl(val);
            }
          }
        } else if (rawImages is String && rawImages.trim().isNotEmpty) {
          final u = _normalizeUrl(rawImages.trim());
          urlsBySize.addAll(<String, String>{'thumb': u, 'medium': u, 'full': u});
        }

        models.add(_CatalogModelEntry(
          slug: mSlug,
          aliases: mAliases,
          minYear: minYear,
          maxYear: maxYear,
          imageUrlsBySize: urlsBySize,
        ));
      }

      out.add(_CatalogBrandEntry(
        slug: slug,
        aliases: aliases,
        models: models,
        sizes: sizes,
      ));
    }

    return out;
  }

  _CatalogBrandEntry? _matchBrand(
      List<_CatalogBrandEntry> brands,
      String normalizedBrand,
      String rawBrand,
      ) {
    final candidates = <String>{
      normalizedBrand.toLowerCase(),
      _alnum(normalizedBrand),
      _fold(rawBrand.trim()),
      _alnum(rawBrand),
    }..removeWhere((e) => e.isEmpty);

    for (final b in brands) {
      if (candidates.contains(b.slug) ||
          candidates.any(b.aliases.contains)) {
        return b;
      }
    }
    return null;
  }

  _CatalogModelEntry? _matchModel({
    required _CatalogBrandEntry brandEntry,
    required String normalizedModel,
    required String rawModel,
    required int year,
  }) {
    final keys = <String>{
      normalizedModel,
      normalizedModel.replaceAll('-', ' '),
      _alnum(normalizedModel),
      _fold(rawModel.trim()),
      _alnum(rawModel),
    }..removeWhere((e) => e.isEmpty);

    final candidates = <_CatalogModelEntry>[];
    for (final m in brandEntry.models) {
      if (keys.contains(m.slug) || keys.any(m.aliases.contains)) {
        candidates.add(m);
      }
    }

    // Prefix match, longest catalog slug first (corolla-cross before corolla).
    if (candidates.isEmpty && normalizedModel.length >= 2) {
      final partial = <_CatalogModelEntry>[];
      for (final m in brandEntry.models) {
        if (m.slug.length >= 2 &&
            (m.slug.startsWith(normalizedModel) ||
                normalizedModel.startsWith(m.slug))) {
          partial.add(m);
        }
      }
      partial.sort((a, b) => b.slug.length.compareTo(a.slug.length));
      candidates.addAll(partial);
    }

    if (candidates.isEmpty) return null;

    if (year > 0) {
      for (final m in candidates) {
        final afterMin = m.minYear == null || year >= m.minYear!;
        final beforeMax = m.maxYear == null || year <= m.maxYear!;
        if (afterMin && beforeMax) {
          return m;
        }
      }
    }

    // Closest valid model-generation entry within the matched model family.
    return candidates.first;
  }

  String _buildImageUrlForModel({
    required _CatalogBrandEntry brandEntry,
    required _CatalogModelEntry modelEntry,
    required VehicleImageSize requestedSize,
  }) {
    final sizeOrder = switch (requestedSize) {
      VehicleImageSize.thumb => const <String>['thumb', 'medium', 'full'],
      VehicleImageSize.medium => const <String>['medium', 'thumb', 'full'],
      VehicleImageSize.full => const <String>['full', 'medium', 'thumb'],
    };

    for (final s in sizeOrder) {
      final explicit = modelEntry.imageUrlsBySize[s];
      if (explicit != null && explicit.isNotEmpty) {
        return explicit;
      }
    }

    final chosenSize = sizeOrder.firstWhere(
          (s) => brandEntry.sizes.contains(s),
      orElse: () => 'medium',
    );

    return '$_imagesBaseUrl/${brandEntry.slug}/${modelEntry.slug}/$chosenSize.webp';
  }

  String _normalizeUrl(String url) {
    if (url.startsWith('http://') || url.startsWith('https://')) {
      return url;
    }
    if (url.startsWith('/')) {
      return 'https://dobbygl.github.io/allbrands-api$url';
    }
    return '$_imagesBaseUrl/$url';
  }

  ResolvedVehicleMedia _sanitizeFailedUrls(ResolvedVehicleMedia entry) {
    final imgOk = entry.imageUrl != null && !_isImageUrlFailed(entry.imageUrl);
    final logoOk = entry.logoSvgUrl != null &&
        !_failedLogoUrls.contains(entry.logoSvgUrl!.trim());
    if (imgOk == (entry.imageUrl != null) &&
        logoOk == (entry.logoSvgUrl != null)) {
      return entry;
    }
    return ResolvedVehicleMedia(
      normalizedBrand: entry.normalizedBrand,
      normalizedModel: entry.normalizedModel,
      imageUrl: imgOk ? entry.imageUrl : null,
      matchedCatalogModel: entry.matchedCatalogModel,
      logoSvgUrl: logoOk ? entry.logoSvgUrl : null,
      logoFallbackAsset: entry.logoFallbackAsset,
      imageFallbackAsset: entry.imageFallbackAsset,
      fromCache: entry.fromCache,
    );
  }

  // ---------------------------------------------------------------------------
  // Persistence (positive results only, with timestamp)
  // ---------------------------------------------------------------------------

  Future<_DiskEntry?> _readDisk(String cacheKey) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('$_prefsResolvedPrefix$cacheKey');
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final url = decoded['imageUrl'];
      final ts = _asInt(decoded['ts']);
      if (url is! String || url.isEmpty || ts == null) return null;
      final age = DateTime.now()
          .difference(DateTime.fromMillisecondsSinceEpoch(ts));
      if (age > _positiveTtl) return null;
      return _DiskEntry(url, decoded['matchedModel'] as String?);
    } catch (_) {
      return null;
    }
  }

  Future<void> _persistResolved(
      String cacheKey,
      ResolvedVehicleMedia res,
      ) async {
    if (!res.hasRemoteImage) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_prefsResolvedPrefix$cacheKey',
        jsonEncode(<String, dynamic>{
          'imageUrl': res.imageUrl,
          'matchedModel': res.matchedCatalogModel,
          'ts': DateTime.now().millisecondsSinceEpoch,
        }),
      );
    } catch (_) {
      // Ignore storage errors.
    }
  }

  String _cacheKey({
    required String brand,
    required String model,
    required int year,
    required VehicleImageSize size,
  }) {
    final b = normalizeBrand(brand).toLowerCase();
    final m = normalizeModelSlug(model, normalizedBrand: b);
    return '$b|$m|$year|${size.name}';
  }

  static void _log(String message) {
    if (kDebugMode) debugPrint('[VehicleMedia] $message');
  }

  static int? _asInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  static String _titleCaseWords(String input) {
    return input
        .split(' ')
        .where((part) => part.isNotEmpty)
        .map((part) => part[0].toUpperCase() + part.substring(1))
        .join(' ');
  }
}

class _DiskEntry {
  const _DiskEntry(this.url, this.matchedModel);
  final String url;
  final String? matchedModel;
}
