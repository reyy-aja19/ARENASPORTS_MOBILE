import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';

class VenueApplicationApiService {
  static const Duration _timeout = Duration(seconds: 30);

  /// Ambil token autentikasi dari SharedPreferences.
  static Future<String?> _token() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('token');
  }

  /// Header default (Authorization + Accept JSON).
  static Future<Map<String, String>> _headers() async {
    final token = await _token();
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  /// Wrapper untuk menangani response API dengan konsisten.
  static Future<Map<String, dynamic>> _handleResponse(http.Response response) {
    final body = jsonDecode(response.body) as Map<String, dynamic>?;
    final data = body ?? <String, dynamic>{};

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return Future.value({
        'status': true,
        'statusCode': response.statusCode,
        'data': data,
        'message': data['message'] ?? '',
      });
    }

    return Future.value({
      'status': false,
      'statusCode': response.statusCode,
      'data': data,
      'message': data['message'] ?? 'Terjadi kesalahan (${response.statusCode}).',
    });
  }

  // ============================================================================
  // USER: Pengajuan Venue
  // ============================================================================

  /// Mengambil data pengajuan venue milik user yang login.
  static Future<Map<String, dynamic>> getMyApplication() async {
    try {
      final headers = await _headers();
      final uri = Uri.parse('${ApiConfig.apiBaseUrl}/venue-application');
      final response = await http.get(uri, headers: headers).timeout(_timeout);
      return await _handleResponse(response);
    } on SocketException {
      return {
        'status': false,
        'message': 'Tidak dapat terhubung ke server. Periksa koneksi internet.',
      };
    } on HttpException {
      return {
        'status': false,
        'message': 'Gagal terhubung ke server.',
      };
    } on FormatException {
      return {
        'status': false,
        'message': 'Format respons dari server tidak valid.',
      };
    } catch (e) {
      return {'status': false, 'message': 'Error: $e'};
    }
  }

  /// Mengirim pengajuan venue baru (dengan upload dokumen sebagai multipart).
  static Future<Map<String, dynamic>> submitApplication({
    required String applicantPhone,
    required String applicantRelationship, // 'owner' | 'manager' | 'representative'
    required String identityNumber,
    required String ownerAddress,
    required bool acceptedTerms,
    required String entityType, // 'Badan Usaha' | 'Perorangan'
    String? businessType,
    required String companyName,
    String? nib,
    required String companyAddress,
    required String city,
    required String province,
    String? companyPhone,
    String? companyDescription,
    required String venueName,
    required String address,
    required String contactPhone,
    required String description,
    required List<String> sports,
    required String ownershipType, // 'Milik Sendiri' | 'Sewa'
    String? googleMapsUrl,
    required String operatingHours,
    double? latitude,
    double? longitude,
    List<String>? facilities,
    List<PickerFile> identityDocument = const [],
    List<PickerFile> ownershipDocument = const [],
    List<PickerFile> leaseDocument = const [],
    List<PickerFile> authorizationDocument = const [],
    List<PickerFile> businessLicense = const [],
    List<PickerFile> venueExteriorPhoto = const [],
    List<PickerFile> venueInteriorPhoto = const [],
    List<PickerFile> courtPhotos = const [],
  }) async {
    try {
      final headers = await _headers();
      // Untuk multipart, gunakan header tanpa Content-Type (http package akan set secara otomatis).
      headers.remove('Content-Type');

      final request = http.MultipartRequest('POST', Uri.parse('${ApiConfig.apiBaseUrl}/venue-application'))
        ..headers.addAll(headers)
        ..fields['applicant_phone'] = applicantPhone
        ..fields['applicant_relationship'] = applicantRelationship
        ..fields['identity_number'] = identityNumber
        ..fields['owner_address'] = ownerAddress
        ..fields['accepted_terms'] = acceptedTerms ? 'true' : 'false'
        ..fields['entity_type'] = entityType
        ..fields['company_name'] = companyName
        ..fields['venue_name'] = venueName
        ..fields['address'] = address
        ..fields['contact_phone'] = contactPhone
        ..fields['description'] = description
        ..fields['sports'] = jsonEncode(sports)
        ..fields['ownership_type'] = ownershipType
        ..fields['operating_hours'] = operatingHours;

      // Opsional fields
      if (businessType != null && businessType.isNotEmpty) {
        request.fields['business_type'] = businessType;
      }
      if (nib != null && nib.isNotEmpty) request.fields['nib'] = nib;
      if (companyAddress != null && companyAddress.isNotEmpty) {
        request.fields['company_address'] = companyAddress;
      }
      if (city.isNotEmpty) request.fields['city'] = city;
      if (province.isNotEmpty) request.fields['province'] = province;
      if (companyPhone != null && companyPhone.isNotEmpty) {
        request.fields['company_phone'] = companyPhone;
      }
      if (companyDescription != null && companyDescription.isNotEmpty) {
        request.fields['company_description'] = companyDescription;
      }
      if (googleMapsUrl != null && googleMapsUrl.isNotEmpty) {
        request.fields['google_maps_url'] = googleMapsUrl;
      }
      if (latitude != null) request.fields['latitude'] = latitude.toString();
      if (longitude != null) request.fields['longitude'] = longitude.toString();
      if (facilities != null && facilities.isNotEmpty) {
        request.fields['facilities'] = jsonEncode(facilities);
      }

      // Helper untuk menambahkan file
      Future<void> addFiles(List<PickerFile> files, String fieldName) async {
        for (final file in files) {
          if (file.path != null) {
            request.files.add(await http.MultipartFile.fromPath(
              fieldName,
              file.path!,
              filename: file.name,
            ));
          } else if (file.bytes != null) {
            request.files.add(http.MultipartFile.fromBytes(
              fieldName,
              file.bytes!,
              filename: file.name,
            ));
          }
        }
      }

      await addFiles(identityDocument, 'identity_document');
      await addFiles(ownershipDocument, 'ownership_document');
      await addFiles(leaseDocument, 'lease_document');
      await addFiles(authorizationDocument, 'authorization_document');
      await addFiles(businessLicense, 'business_license');
      await addFiles(venueExteriorPhoto, 'venue_exterior_photo');
      await addFiles(venueInteriorPhoto, 'venue_interior_photo');
      await addFiles(courtPhotos, 'court_photos');

      final streamedResponse = await request.send().timeout(_timeout);
      final response = await http.Response.fromStream(streamedResponse);
      return await _handleResponse(response);
    } on SocketException {
      return {
        'status': false,
        'message': 'Tidak dapat terhubung ke server. Periksa koneksi internet.',
      };
    } on HttpException {
      return {'status': false, 'message': 'Gagal terhubung ke server.'};
    } on FormatException {
      return {
        'status': false,
        'message': 'Format respons dari server tidak valid.',
      };
    } catch (e) {
      return {'status': false, 'message': 'Error: $e'};
    }
  }

  // ============================================================================
  // SUPERADMIN: Daftar pengajuan (untuk web view / admin panel)
  // Catatan: Endpoint approve/reject di Laravel adalah route web (session-based).
  // Untuk Flutter mobile, kita asumsikan superadmin mengakses lewat web browser
  // atau endpoint API tambahan akan dibuat di Laravel.
  // ============================================================================

  static Future<Map<String, dynamic>> listApplications({
    String? status,
    String? q,
  }) async {
    try {
      final headers = await _headers();
      final uri = Uri.parse('${ApiConfig.apiBaseUrl}/venue-application')
          .replace(queryParameters: {
            if (status != null && status.isNotEmpty) 'status': status,
            if (q != null && q.isNotEmpty) 'q': q,
          }..removeWhere((_, v) => v == null));
      final response = await http.get(uri, headers: headers).timeout(_timeout);
      return await _handleResponse(response);
    } on SocketException {
      return {
        'status': false,
        'message': 'Tidak dapat terhubung ke server. Periksa koneksi internet.',
      };
    } catch (e) {
      return {'status': false, 'message': 'Error: $e'};
    }
  }
}

/// Representasi file yang dipilih untuk upload.
class PickerFile {
  final String? path;
  final List<int>? bytes;
  final String name;

  PickerFile({this.path, this.bytes, required this.name});

  factory PickerFile.fromXFile(XFile xFile) {
    return PickerFile(path: xFile.path, name: xFile.name);
  }
}



