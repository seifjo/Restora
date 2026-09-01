/// Restaurant catalog models from Supabase.
library;

import 'package:restora_customer/utils/format.dart';

class RestaurantSummary {
  RestaurantSummary({
    required this.id,
    required this.name,
    this.description,
    this.logo,
    this.coverImage,
    this.address,
    this.deliveryFee = 0,
    this.minimumOrder = 0,
    this.averageRating = 0,
    this.ratingCount = 0,
    this.isFeatured = false,
    this.availabilityStatus = 'open',
    this.updatedAt,
  });

  factory RestaurantSummary.fromMap(Map<String, dynamic> m) {
    DateTime? updatedAt;
    final rawUpdated = m['updated_at'];
    if (rawUpdated is String) {
      updatedAt = DateTime.tryParse(rawUpdated);
    }
    return RestaurantSummary(
      id: m['id'] as String,
      name: m['name'] as String,
      description: m['description'] as String?,
      logo: m['logo'] as String?,
      coverImage: m['cover_image'] as String?,
      address: m['address'] as String?,
      deliveryFee: (m['delivery_fee'] as num?)?.toDouble() ?? 0,
      minimumOrder: (m['minimum_order'] as num?)?.toDouble() ?? 0,
      averageRating: (m['average_rating'] as num?)?.toDouble() ?? 0,
      ratingCount: (m['rating_count'] as num?)?.toInt() ?? 0,
      isFeatured: m['is_featured'] as bool? ?? false,
      availabilityStatus: m['availability_status'] as String? ?? 'open',
      updatedAt: updatedAt,
    );
  }

  final String id;
  final String name;
  final String? description;
  final String? logo;
  final String? coverImage;
  final String? address;
  final double deliveryFee;
  final double minimumOrder;
  final double averageRating;
  final int ratingCount;
  final bool isFeatured;
  final String availabilityStatus;
  final DateTime? updatedAt;

  bool get isOpen => availabilityStatus == 'open' || availabilityStatus == 'busy';

  RestaurantSummary withBranding({String? logo, String? coverImage}) {
    return RestaurantSummary(
      id: id,
      name: name,
      description: description,
      logo: logo ?? this.logo,
      coverImage: coverImage ?? this.coverImage,
      address: address,
      deliveryFee: deliveryFee,
      minimumOrder: minimumOrder,
      averageRating: averageRating,
      ratingCount: ratingCount,
      isFeatured: isFeatured,
      availabilityStatus: availabilityStatus,
      updatedAt: updatedAt,
    );
  }
}

class CategorySummary {
  CategorySummary({required this.id, required this.name, this.sortOrder = 0});

  factory CategorySummary.fromMap(Map<String, dynamic> m) {
    return CategorySummary(
      id: m['id'] as String,
      name: m['name'] as String,
      sortOrder: (m['sort_order'] as num?)?.toInt() ?? 0,
    );
  }

  final String id;
  final String name;
  final int sortOrder;
}

class ProductSummary {
  ProductSummary({
    required this.id,
    required this.restaurantId,
    required this.categoryId,
    required this.name,
    this.description,
    required this.price,
    this.discountPrice,
    this.imageUrl,
    this.preparationTimeMinutes,
    this.isAvailable = true,
  });

  factory ProductSummary.fromMap(Map<String, dynamic> m) {
    return ProductSummary(
      id: m['id'] as String,
      restaurantId: m['restaurant_id'] as String,
      categoryId: m['category_id'] as String,
      name: m['name'] as String,
      description: m['description'] as String?,
      price: (m['price'] as num).toDouble(),
      discountPrice: (m['discount_price'] as num?)?.toDouble(),
      imageUrl: m['image_url'] as String?,
      preparationTimeMinutes: (m['preparation_time_minutes'] as num?)?.toInt(),
      isAvailable: m['is_available'] as bool? ?? true,
    );
  }

  final String id;
  final String restaurantId;
  final String categoryId;
  final String name;
  final String? description;
  final double price;
  final double? discountPrice;
  final String? imageUrl;
  final int? preparationTimeMinutes;
  final bool isAvailable;

  double get effectivePrice => discountPrice ?? price;
}

class ProductOption {
  ProductOption({
    required this.id,
    required this.groupName,
    required this.name,
    this.priceAdjustment = 0,
    this.isDefault = false,
  });

  factory ProductOption.fromMap(Map<String, dynamic> m) {
    return ProductOption(
      id: m['id'] as String,
      groupName: m['group_name'] as String? ?? 'Extras',
      name: m['name'] as String,
      priceAdjustment: (m['price_adjustment'] as num?)?.toDouble() ?? 0,
      isDefault: m['is_default'] as bool? ?? false,
    );
  }

  final String id;
  final String groupName;
  final String name;
  final double priceAdjustment;
  final bool isDefault;
}

class CustomerAddress {
  CustomerAddress({
    required this.id,
    required this.label,
    required this.addressLine,
    this.city,
    this.latitude,
    this.longitude,
    this.instructions,
    this.isDefault = false,
  });

  factory CustomerAddress.fromMap(Map<String, dynamic> m) {
    return CustomerAddress(
      id: m['id'] as String,
      label: m['label'] as String? ?? 'Home',
      addressLine: m['address_line'] as String,
      city: m['city'] as String?,
      latitude: (m['latitude'] as num?)?.toDouble(),
      longitude: (m['longitude'] as num?)?.toDouble(),
      instructions: m['delivery_instructions'] as String?,
      isDefault: m['is_default'] as bool? ?? false,
    );
  }

  final String id;
  final String label;
  final String addressLine;
  final String? city;
  final double? latitude;
  final double? longitude;
  final String? instructions;
  final bool isDefault;

  String get display => city != null ? '$addressLine, $city' : addressLine;
}

class CustomerOrder {
  CustomerOrder({
    required this.id,
    required this.orderNumber,
    required this.restaurantId,
    required this.orderType,
    required this.status,
    required this.total,
    required this.createdAt,
    this.orderReference,
    this.deliveryAddress,
    this.riderId,
  });

  factory CustomerOrder.fromMap(Map<String, dynamic> m) {
    return CustomerOrder(
      id: m['id'] as String,
      orderNumber: (m['order_number'] as num).toInt(),
      orderReference: m['order_reference'] as String?,
      restaurantId: m['restaurant_id'] as String,
      orderType: m['order_type'] as String,
      status: m['status'] as String,
      total: (m['total'] as num).toDouble(),
      createdAt: DateTime.parse(m['created_at'] as String),
      deliveryAddress: m['delivery_address'] as String?,
      riderId: m['rider_id'] as String?,
    );
  }

  final String id;
  final int orderNumber;

  /// Unique 12-digit reference. The customer only ever sees [shortTag], the
  /// last four digits, which is short enough to read out to support while the
  /// full reference stays unique across restaurants.
  final String? orderReference;
  final String restaurantId;
  final String orderType;
  final String status;
  final double total;
  final DateTime createdAt;
  final String? deliveryAddress;
  final String? riderId;

  String get shortTag => orderTag(orderReference, orderNumber);

  bool get isOutForDelivery =>
      status == 'out_for_delivery' ||
      status == 'picked_up' ||
      status == 'on_the_way';
}

class OrderStatusEvent {
  OrderStatusEvent({
    required this.status,
    required this.createdAt,
    this.note,
  });

  factory OrderStatusEvent.fromMap(Map<String, dynamic> m) {
    return OrderStatusEvent(
      status: m['status'] as String,
      createdAt: DateTime.parse(m['created_at'] as String),
      note: m['note'] as String?,
    );
  }

  final String status;
  final DateTime createdAt;
  final String? note;
}
