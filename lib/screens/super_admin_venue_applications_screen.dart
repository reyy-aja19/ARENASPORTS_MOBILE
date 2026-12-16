import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import '../theme/app_theme.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';
import '../models/venue_application_model.dart';
import '../widgets/arena_refresh_indicator.dart';

class SuperAdminVenueApplicationsScreen extends StatefulWidget {
  const SuperAdminVenueApplicationsScreen({super.key});

  @override
  State<SuperAdminVenueApplicationsScreen> createState() =>
      _SuperAdminVenueApplicationsScreenState();
}

class _SuperAdminVenueApplicationsScreenState
    extends State<SuperAdminVenueApplicationsScreen> {
  List<VenueApplication> _applications = [];
  bool _isLoading = true;
  String _filterStatus = 'all';
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadApplications();
  }

  Future<void> _loadApplications() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      if (token == null || token.isEmpty) {
        setState(() {
          _error = 'Anda belum login.';
          _isLoading = false;
        });
        return;
      }

      final headers = {
        'Accept': 'application/json',
        'Authorization': 'Bearer $token',
      };

      final query = <String, String>{};
      if (_filterStatus != 'all') query['status'] = _filterStatus;

      final uri = Uri.parse('${ApiConfig.apiBaseUrl}/venue-application')
          .replace(queryParameters: query);

      final response = await http.get(uri, headers: headers).timeout(
        const Duration(seconds: 30),
      );
      final data = jsonDecode(response.body) as Map<String, dynamic>?;

      if (response.statusCode >= 200 && response.statusCode < 300) {
        final apps = data?['application'] != null
            ? [VenueApplication.fromMap(data!['application'])]
            : <VenueApplication>[];
        setState(() {
          _applications = apps;
          _isLoading = false;
        });
      } else {
        setState(() {
          _error = data?['message'] ?? 'Gagal memuat pengajuan.';
          _isLoading = false;
        });
      }
    } catch (e) {
      setState(() {
        _error = 'Error: $e';
        _isLoading = false;
      });
    }
  }

  int get _pendingCount =>
      _applications.where((a) => a.status == 'pending' || a.status == 'Menunggu').length;
  int get _approvedCount =>
      _applications.where((a) => a.status == 'approved' || a.status == 'Disetujui').length;
  int get _rejectedCount =>
      _applications.where((a) => a.status == 'rejected' || a.status == 'Ditolak').length;

  Future<void> _processApplication(VenueApplication app, String action) async {
    String? rejectionNote;
    if (action == 'reject') {
      rejectionNote = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Alasan Penolakan'),
          content: TextField(
            autofocus: true,
            decoration: const InputDecoration(
              hintText: 'Masukkan alasan penolakan',
              border: OutlineInputBorder(),
            ),
            maxLines: 3,
            onChanged: (v) => rejectionNote = v,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, rejectionNote),
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              child: const Text('Tolak'),
            ),
          ],
        ),
      );
      if (rejectionNote == null || rejectionNote!.trim().isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Alasan penolakan wajib diisi.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    }

    if (!mounted) return;
    setState(() => _isLoading = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final prefs = await SharedPreferences.getInstance();
      final token = prefs.getString('token');
      final response = await http.post(
        Uri.parse(
            '${ApiConfig.apiBaseUrl}/venue-applications/${app.id}/$action'),
        headers: {
          'Accept': 'application/json',
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
        body: jsonEncode({'admin_note': rejectionNote}),
      );

      final data = jsonDecode(response.body) as Map<String, dynamic>?;

      if (response.statusCode >= 200 && response.statusCode < 300) {
        await _loadApplications();
        if (!mounted) return;
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              action == 'approve'
                  ? 'Pengajuan disetujui. Role pengguna diubah menjadi Admin Venue.'
                  : 'Pengajuan ditolak.',
            ),
            backgroundColor: action == 'approve'
                ? AppColors.primary
                : Colors.red,
          ),
        );
      } else {
        if (!mounted) return;
        messenger.showSnackBar(
          SnackBar(
            content: Text(data?['message'] ?? 'Gagal memproses pengajuan.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error: $e'), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Widget _statusChip(String status) {
    Color color;
    switch (status) {
      case 'pending':
      case 'Menunggu':
        color = const Color(0xFFF59E0B);
        break;
      case 'revision':
      case 'Perlu Revisi':
        color = const Color(0xFF8B5CF6);
        break;
      case 'approved':
      case 'Disetujui':
        color = const Color(0xFF10B981);
        break;
      case 'rejected':
      case 'Ditolak':
        color = const Color(0xFFEF4444);
        break;
      default:
        color = Colors.grey;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        _appStatusLabel(status),
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  String _appStatusLabel(String status) {
    switch (status) {
      case 'pending':
      case 'Menunggu':
        return 'Menunggu Verifikasi';
      case 'revision':
      case 'Perlu Revisi':
        return 'Perlu Revisi';
      case 'approved':
      case 'Disetujui':
        return 'Disetujui';
      case 'rejected':
      case 'Ditolak':
        return 'Ditolak';
      default:
        return status;
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filterStatus == 'all'
        ? _applications
        : _applications.where((a) {
            final s = a.status;
            if (_filterStatus == 'pending') return s == 'pending' || s == 'Menunggu';
            if (_filterStatus == 'revision') return s == 'revision' || s == 'Perlu Revisi';
            if (_filterStatus == 'approved') return s == 'approved' || s == 'Disetujui';
            if (_filterStatus == 'rejected') return s == 'rejected' || s == 'Ditolak';
            return true;
          }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Manajemen Pengajuan Pengelola'),
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.filter_list),
            onSelected: (v) {
              setState(() => _filterStatus = v);
              _loadApplications();
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'all', child: Text('Semua')),
              PopupMenuItem(value: 'pending', child: Text('Menunggu')),
              PopupMenuItem(value: 'revision', child: Text('Revisi')),
              PopupMenuItem(value: 'approved', child: Text('Disetujui')),
              PopupMenuItem(value: 'rejected', child: Text('Ditolak')),
            ],
          ),
        ],
      ),
      body: _isLoading
          ? Center(child: CircularProgressIndicator())
          : ArenaRefreshIndicator(
              onRefresh: _loadApplications,
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Expanded(
                          child: _summaryCard('Total', '${_applications.length}', context.appColors.textPrimary),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _summaryCard('Menunggu', '$_pendingCount', const Color(0xFFF59E0B)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _summaryCard('Disetujui', '$_approvedCount', const Color(0xFF10B981)),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _summaryCard('Ditolak', '$_rejectedCount', const Color(0xFFEF4444)),
                        ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: filtered.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.assignment_outlined, size: 64, color: context.appColors.textSecondary),
                                const SizedBox(height: 12),
                                Text(
                                  _error != null ? _error! : 'Belum ada pengajuan venue.',
                                  style: TextStyle(color: context.appColors.textSecondary, fontSize: 14),
                                ),
                              ],
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.all(16),
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                              final app = filtered[index];
                              return Card(
                                margin: EdgeInsets.only(bottom: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Padding(
                                  padding: EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  app.venueName,
                                                  style: TextStyle(
                                                    fontSize: 16,
                                                    fontWeight: FontWeight.bold,
                                                    color: context.appColors.textPrimary,
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  'Pemohon: ${app.userName ?? app.userEmail ?? 'ID #${app.userId}'}',
                                                  style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
                                                ),
                                                const SizedBox(height: 8),
                                                Text(
                                                  app.address,
                                                  style: TextStyle(fontSize: 13, color: Colors.grey.shade800),
                                                  maxLines: 2,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ],
                                            ),
                                          ),
                                          _statusChip(app.status),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          const Icon(Icons.location_on, size: 14, color: AppColors.primary),
                                          const SizedBox(width: 6),
                                          Expanded(
                                            child: Text(
                                              '${app.city ?? '-'} / ${app.province ?? '-'}',
                                              style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Row(
                                        children: [
                                          const Icon(Icons.phone, size: 14, color: AppColors.primary),
                                          const SizedBox(width: 6),
                                          Text(
                                            app.contactPhone,
                                            style: TextStyle(fontSize: 12, color: context.appColors.textSecondary),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.end,
                                        children: [
                                          if (app.status == 'pending' || app.status == 'Menunggu' ||
                                              app.status == 'revision' || app.status == 'Perlu Revisi') ...[
                                            TextButton(
                                              onPressed: () => _processApplication(app, 'reject'),
                                              child: const Text('Tolak', style: TextStyle(color: Colors.red)),
                                            ),
                                            const SizedBox(width: 8),
                                            ElevatedButton(
                                              onPressed: () => _processApplication(app, 'approve'),
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: AppColors.primary,
                                                foregroundColor: Colors.white,
                                                shape: RoundedRectangleBorder(
                                                  borderRadius: BorderRadius.circular(8),
                                                ),
                                              ),
                                              child: const Text('Setujui'),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
    );
  }

  Widget _summaryCard(String label, String value, Color color) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: color)),
        ],
      ),
    );
  }
}

