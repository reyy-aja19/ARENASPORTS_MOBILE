class VenueApplication {
  final int id;
  final int userId;
  final String venueName;
  final String address;
  final String contactPhone;
  final String? description;
  final List<String>? sports;
  final String status; // 'pending', 'revision', 'approved', 'rejected'
  final String? adminNote;
  final int? reviewedBy;
  final String? reviewedAt;
  final String? applicantPhone;
  final String? ownershipType;
  final String? googleMapsUrl;
  final double? latitude;
  final double? longitude;
  final String? operatingHours;
  final String? city;
  final String? province;
  final String? entityType;
  final String? companyName;
  final String? nib;
  final String? identityNumber;
  final String? ownerAddress;
  final String? companyAddress;
  final String? companyPhone;
  final String? companyDescription;
  final String? applicantRelationship;
  final List<String>? facilities;
  final List<String>? operatingDays;
  final String? openingTime;
  final String? closingTime;
  final String createdAt;
  final String? updatedAt;

  // User info (eager loaded from Laravel)
  final String? userName;
  final String? userEmail;
  final String? userRole;

  VenueApplication({
    required this.id,
    required this.userId,
    required this.venueName,
    required this.address,
    required this.contactPhone,
    this.description,
    this.sports,
    required this.status,
    this.adminNote,
    this.reviewedBy,
    this.reviewedAt,
    this.applicantPhone,
    this.ownershipType,
    this.googleMapsUrl,
    this.latitude,
    this.longitude,
    this.operatingHours,
    this.city,
    this.province,
    this.entityType,
    this.companyName,
    this.nib,
    this.identityNumber,
    this.ownerAddress,
    this.companyAddress,
    this.companyPhone,
    this.companyDescription,
    this.applicantRelationship,
    this.facilities,
    this.operatingDays,
    this.openingTime,
    this.closingTime,
    required this.createdAt,
    this.updatedAt,
    this.userName,
    this.userEmail,
    this.userRole,
  });

  factory VenueApplication.fromMap(Map<String, dynamic> m) {
    return VenueApplication(
      id: (m['id'] as num).toInt(),
      userId: (m['user_id'] as num).toInt(),
      venueName: m['venue_name'] ?? '',
      address: m['address'] ?? '',
      contactPhone: m['contact_phone'] ?? '',
      description: m['description'],
      sports: m['sports'] != null
          ? (m['sports'] as List).cast<String>()
          : null,
      status: m['status'] ?? 'pending',
      adminNote: m['admin_note'],
      reviewedBy: m['reviewed_by'] != null ? (m['reviewed_by'] as num).toInt() : null,
      reviewedAt: m['reviewed_at'],
      applicantPhone: m['applicant_phone'],
      ownershipType: m['ownership_type'],
      googleMapsUrl: m['google_maps_url'],
      latitude: m['latitude'] != null ? (m['latitude'] as num).toDouble() : null,
      longitude: m['longitude'] != null ? (m['longitude'] as num).toDouble() : null,
      operatingHours: m['operating_hours'],
      city: m['city'],
      province: m['province'],
      entityType: m['entity_type'],
      companyName: m['company_name'],
      nib: m['nib'],
      identityNumber: m['identity_number'],
      ownerAddress: m['owner_address'],
      companyAddress: m['company_address'],
      companyPhone: m['company_phone'],
      companyDescription: m['company_description'],
      applicantRelationship: m['applicant_relationship'],
      facilities: m['facilities'] != null ? (m['facilities'] as List).cast<String>() : null,
      operatingDays: m['operating_days'] != null ? (m['operating_days'] as List).cast<String>() : null,
      openingTime: m['opening_time'],
      closingTime: m['closing_time'],
      createdAt: m['created_at'] ?? '',
      updatedAt: m['updated_at'],
      userName: m['user']?['name'],
      userEmail: m['user']?['email'],
      userRole: m['user']?['role'],
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'user_id': userId,
      'venue_name': venueName,
      'address': address,
      'contact_phone': contactPhone,
      'description': description,
      'sports': sports,
      'status': status,
      'admin_note': adminNote,
      'reviewed_by': reviewedBy,
      'reviewed_at': reviewedAt,
      'applicant_phone': applicantPhone,
      'ownership_type': ownershipType,
      'google_maps_url': googleMapsUrl,
      'latitude': latitude,
      'longitude': longitude,
      'operating_hours': operatingHours,
      'city': city,
      'province': province,
      'entity_type': entityType,
      'company_name': companyName,
      'nib': nib,
      'identity_number': identityNumber,
      'owner_address': ownerAddress,
      'company_address': companyAddress,
      'company_phone': companyPhone,
      'company_description': companyDescription,
      'applicant_relationship': applicantRelationship,
      'facilities': facilities,
      'operating_days': operatingDays,
      'opening_time': openingTime,
      'closing_time': closingTime,
      'created_at': createdAt,
      'updated_at': updatedAt,
    };
  }

  String get statusLabel {
    switch (status) {
      case 'pending':
        return 'Menunggu Verifikasi';
      case 'revision':
        return 'Perlu Revisi';
      case 'approved':
        return 'Disetujui';
      case 'rejected':
        return 'Ditolak';
      case 'Menunggu':
        return 'Menunggu Verifikasi';
      case 'Perlu Revisi':
        return 'Perlu Revisi';
      case 'Disetujui':
        return 'Disetujui';
      case 'Ditolak':
        return 'Ditolak';
      default:
        return status;
    }
  }

  String get statusColorHex {
    switch (status) {
      case 'pending':
      case 'Menunggu':
        return '#F59E0B';
      case 'revision':
      case 'Perlu Revisi':
        return '#8B5CF6';
      case 'approved':
      case 'Disetujui':
        return '#10B981';
      case 'rejected':
      case 'Ditolak':
        return '#EF4444';
      default:
        return '#6B7280';
    }
  }
}
