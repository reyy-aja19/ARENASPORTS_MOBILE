import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../services/api_client.dart';
import '../services/venue_geocoding_service.dart';
import '../theme/app_theme.dart';

class VenueLocationPickResult {
  const VenueLocationPickResult({
    required this.point,
    this.selectedAddress,
  });

  final LatLng point;
  final String? selectedAddress;
}

class VenueLocationPickerDialog extends StatefulWidget {
  const VenueLocationPickerDialog({
    super.key,
    required this.initialPoint,
    required this.hasInitialCoordinates,
    this.city,
    this.province,
  });

  final LatLng initialPoint;
  final bool hasInitialCoordinates;
  final String? city;
  final String? province;

  @override
  State<VenueLocationPickerDialog> createState() =>
      _VenueLocationPickerDialogState();
}

class _VenueLocationPickerDialogState extends State<VenueLocationPickerDialog> {
  static const Color _green = Color(0xFF00A32A);
  static const Color _dark = Color(0xFF1E2A2B);

  late final MapController _mapController;
  late final TextEditingController _searchController;

  late LatLng _selected;
  String? _selectedLocationName;
  String? _selectedLocationAddress;

  Timer? _debounce;
  bool _searching = false;
  String? _searchError;
  bool _hasSearched = false;
  int _searchSeq = 0;
  List<VenueGeocodeResult> _results = const [];

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _searchController = TextEditingController();
    _selected = widget.initialPoint;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    final trimmed = value.trim();
    if (trimmed.length < 3) {
      setState(() {
        _searching = false;
        _searchError = null;
        if (trimmed.isEmpty) {
          _results = const [];
          _hasSearched = false;
        }
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 500), () {
      _runSearch(trimmed);
    });
  }

  Future<void> _runSearch([String? overrideQuery]) async {
    _debounce?.cancel();
    final query = (overrideQuery ?? _searchController.text).trim();
    if (query.length < 2) {
      setState(() {
        _searchError = 'Masukkan minimal 2 karakter untuk mencari lokasi.';
        _results = const [];
        _hasSearched = false;
      });
      return;
    }

    final seq = ++_searchSeq;
    setState(() {
      _searching = true;
      _searchError = null;
    });

    try {
      final list = await VenueGeocodingService.instance.search(
        query: query,
        city: widget.city,
        province: widget.province,
      );
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _results = list;
        _hasSearched = true;
        _searching = false;
      });
    } on ApiException catch (e) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searching = false;
        _hasSearched = true;
        _results = const [];
        _searchError = e.message;
      });
    } catch (_) {
      if (!mounted || seq != _searchSeq) return;
      setState(() {
        _searching = false;
        _hasSearched = true;
        _results = const [];
        _searchError =
            'Gagal menghubungi layanan pencarian lokasi. Periksa koneksi internet atau pilih titik di peta.';
      });
    }
  }

  void _selectResult(VenueGeocodeResult item) {
    FocusScope.of(context).unfocus();
    final point = LatLng(item.lat, item.lon);
    setState(() {
      _selected = point;
      _selectedLocationName = item.name;
      _selectedLocationAddress = item.displayName;
      _results = const [];
      _hasSearched = false;
      _searchError = null;
    });
    _mapController.move(point, 16);
  }

  void _onMarkerDrag(DragUpdateDetails details) {
    final camera = _mapController.camera;
    final currentPixel = camera.latLngToScreenPoint(_selected);
    final nextPixel = math.Point<double>(
      currentPixel.x + details.delta.dx,
      currentPixel.y + details.delta.dy,
    );
    final nextLatLng = camera.pointToLatLng(nextPixel);
    final clampedLat = math.max(-85.0, math.min(85.0, nextLatLng.latitude));
    final clampedLng = math.max(-180.0, math.min(180.0, nextLatLng.longitude));
    setState(() {
      _selected = LatLng(clampedLat, clampedLng);
      _selectedLocationName = null;
      _selectedLocationAddress = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final areaLabel = [
      if (widget.city != null && widget.city!.trim().isNotEmpty)
        widget.city!.trim(),
      if (widget.province != null && widget.province!.trim().isNotEmpty)
        widget.province!.trim(),
    ].join(', ');

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SizedBox(
        width: math.min(size.width * 0.94, 520),
        height: math.min(size.height * 0.86, 650),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 10, 8),
              child: Row(
                children: [
                  const Icon(Icons.location_on, color: _green, size: 22),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Pilih Lokasi Venue',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: _dark,
                          ),
                        ),
                        if (areaLabel.isNotEmpty)
                          Text(
                            'Area: $areaLabel',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                    tooltip: 'Tutup',
                  ),
                ],
              ),
            ),

            // Search bar
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: _onSearchChanged,
                      onSubmitted: (_) => _runSearch(),
                      textInputAction: TextInputAction.search,
                      style: const TextStyle(fontSize: 13),
                      decoration: InputDecoration(
                        hintText: 'Cari venue, jalan, desa, kecamatan...',
                        hintStyle: const TextStyle(fontSize: 12),
                        prefixIcon: const Icon(Icons.search, size: 20),
                        suffixIcon: _searchController.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchController.clear();
                                  setState(() {
                                    _results = const [];
                                    _searchError = null;
                                    _hasSearched = false;
                                  });
                                },
                              )
                            : null,
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _searching ? null : () => _runSearch(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _green,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: _searching
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Cari',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                  ),
                ],
              ),
            ),

            // Status / Results list
            if (_searching)
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  children: [
                    SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: _green,
                      ),
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Mencari lokasi...',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                  ],
                ),
              )
            else if (_searchError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        size: 16,
                        color: Colors.red.shade700,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _searchError!,
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.red.shade800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (_hasSearched && _results.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amber.shade200),
                  ),
                  child: Text(
                    'Lokasi tidak ditemukan. Coba kata kunci lain atau ketuk peta langsung.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.amber.shade900,
                    ),
                  ),
                ),
              )
            else if (_results.isNotEmpty)
              Container(
                margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                constraints: const BoxConstraints(maxHeight: 170),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade300),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 8,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _results.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: Colors.grey.shade200),
                  itemBuilder: (context, index) {
                    final item = _results[index];
                    return ListTile(
                      dense: true,
                      leading: const Icon(
                        Icons.place_outlined,
                        color: _green,
                        size: 20,
                      ),
                      title: Text(
                        item.name,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        item.displayName,
                        style: TextStyle(
                          fontSize: 11,
                          color: Colors.grey.shade700,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      onTap: () => _selectResult(item),
                    );
                  },
                ),
              ),

            // Map
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: FlutterMap(
                    mapController: _mapController,
                    options: MapOptions(
                      initialCenter: _selected,
                      initialZoom: widget.hasInitialCoordinates ? 16 : 12,
                      onTap: (_, point) {
                        setState(() {
                          _selected = point;
                          _selectedLocationName = null;
                          _selectedLocationAddress = null;
                        });
                      },
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.arenasports.mobile',
                      ),
                      MarkerLayer(
                        markers: [
                          Marker(
                            point: _selected,
                            width: 46,
                            height: 46,
                            child: GestureDetector(
                              onPanUpdate: _onMarkerDrag,
                              child: const Icon(
                                Icons.location_pin,
                                color: AppColors.primary,
                                size: 44,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const RichAttributionWidget(
                        attributions: [
                          TextSourceAttribution('OpenStreetMap contributors'),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Selected info & actions
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_selectedLocationName != null ||
                      _selectedLocationAddress != null) ...[
                    Container(
                      width: double.infinity,
                      margin: const EdgeInsets.only(bottom: 6),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: context.appColors.lightGreen,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: context.isDark
                              ? const Color(0xFF2B5B45)
                              : const Color(0xFFBBF7D0),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_selectedLocationName != null)
                            Text(
                              _selectedLocationName!,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: context.isDark
                                    ? const Color(0xFF6EE7B7)
                                    : const Color(0xFF166534),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          if (_selectedLocationAddress != null)
                            Text(
                              _selectedLocationAddress!,
                              style: const TextStyle(
                                fontSize: 11,
                                color: Color(0xFF334155),
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                  ],
                  Text(
                    'Lat: ${_selected.latitude.toStringAsFixed(6)}, Lng: ${_selected.longitude.toStringAsFixed(6)}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: _dark,
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Ketuk peta atau seret pin untuk menyesuaikan titik lokasi.',
                    style: TextStyle(fontSize: 11, color: Colors.grey),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Batal'),
                      ),
                      const SizedBox(width: 8),
                      ElevatedButton.icon(
                        onPressed: () => Navigator.pop(
                          context,
                          VenueLocationPickResult(
                            point: _selected,
                            selectedAddress: _selectedLocationAddress,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _green,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('Gunakan Lokasi'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
