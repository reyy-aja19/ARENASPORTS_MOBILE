from pathlib import Path
p = Path(r"lib\screens\request_admin_screen.dart")
s=p.read_text(encoding='utf-8')
old = """  List<Widget> _buildStepDocuments() {"""
new = r"""  Future<void> _openMapPicker() async {
    double? lat = double.tryParse(_latitude.text.trim());
    double? lng = double.tryParse(_longitude.text.trim());
    LatLng selected = (lat != null && lng != null)
        ? LatLng(lat, lng)
        : const LatLng(-6.200000, 106.816666); // default Jakarta

    final result = await showDialog<LatLng>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setModal) {
          return AlertDialog(
            title: const Text('Pilih Lokasi Venue'),
            contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            content: SizedBox(
              width: MediaQuery.of(ctx).size.width * 0.9,
              height: 420,
              child: Column(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: FlutterMap(
                        options: MapOptions(
                          initialCenter: selected,
                          initialZoom: 15,
                          onTap: (_, point) => setModal(() => selected = point),
                        ),
                        children: [
                          TileLayer(
                            urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                            userAgentPackageName: 'com.arenasports.mobile',
                          ),
                          MarkerLayer(markers: [
                            Marker(
                              point: selected,
                              width: 42,
                              height: 42,
                              child: const Icon(Icons.location_pin, color: Color(0xFF00A32A), size: 42),
                            ),
                          ]),
                          const RichAttributionWidget(attributions: [TextSourceAttribution('OpenStreetMap contributors')]),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text('Lat: ${selected.latitude.toStringAsFixed(6)}, Lng: ${selected.longitude.toStringAsFixed(6)}',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  const Text('Tap peta untuk memilih titik lokasi venue.', style: TextStyle(fontSize: 11, color: Colors.grey)),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Batal')),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, selected),
                style: ElevatedButton.styleFrom(backgroundColor: _green, foregroundColor: Colors.white),
                child: const Text('Gunakan Lokasi'),
              ),
            ],
          );
        });
      },
    );

    if (result == null || !mounted) return;
    setState(() {
      _latitude.text = result.latitude.toStringAsFixed(7);
      _longitude.text = result.longitude.toStringAsFixed(7);
    });
    _scheduleDraftSave();
  }

  List<Widget> _buildStepDocuments() {"""
if old not in s:
    print('NOT FOUND'); raise SystemExit(1)
p.write_text(s.replace(old,new,1), encoding='utf-8')
print('ok')
