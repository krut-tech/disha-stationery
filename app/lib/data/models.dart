double numD(dynamic v) => (v as num?)?.toDouble() ?? 0;

class Category {
  Category({required this.id, required this.name, required this.visibleOnWeb});
  final String id;
  final String name;
  final bool visibleOnWeb;

  factory Category.fromMap(Map<String, dynamic> m) => Category(
        id: m['id'] as String,
        name: m['name'] as String,
        visibleOnWeb: (m['visible_on_web'] as bool?) ?? true,
      );
}

/// GST rates offered in product and bill forms.
const gstRates = [0.0, 5.0, 12.0, 18.0, 28.0, 40.0];

class Product {
  Product({
    required this.id,
    required this.name,
    this.categoryId,
    this.brand,
    this.barcode,
    this.imageUrl, this.packetSize, this.boxSize,
    this.hsn,
    required this.gstRate,
    required this.purchasePrice,
    this.mrp,
    required this.retailPrice,
    this.wholesalePrice,
    required this.stock,
    required this.minStock,
    required this.unit,
    required this.visibleOnWeb,
    required this.active,
  });

  final String id;
  final String name;
  final String? categoryId;
  final String? brand;
  final String? barcode;
  final String? imageUrl;
  final int? packetSize, boxSize;
  bool get pieces => {'pcs','pc','piece','pieces','nos'}.contains(unit.trim().toLowerCase());
  Map<String,int> get packs => {
    if(!pieces) unit:1,
    if(pieces)...{
      'Piece':1, if(packetSize!=null) 'Packet':packetSize!, 'Dozen':12,
      if(boxSize!=null) 'Box':boxSize!,
    },
  };
  final String? hsn;
  final double gstRate;
  final double purchasePrice;
  final double? mrp;
  final double retailPrice;
  final double? wholesalePrice;
  final int stock;
  final int minStock;
  final String unit;
  final bool visibleOnWeb;
  final bool active;

  bool get isLow => active && stock <= minStock;

  factory Product.fromMap(Map<String, dynamic> m) => Product(
        id: m['id'] as String,
        name: m['name'] as String,
        categoryId: m['category_id'] as String?,
        brand: m['brand'] as String?,
        barcode: m['barcode'] as String?,
        packetSize:m['packet_size'], boxSize:m['box_size'], imageUrl: m['image_url'] as String?,
        hsn: m['hsn'] as String?,
        gstRate: numD(m['gst_rate']),
        purchasePrice: numD(m['purchase_price']),
        mrp: (m['mrp'] as num?)?.toDouble(),
        retailPrice: numD(m['retail_price']),
        wholesalePrice: (m['wholesale_price'] as num?)?.toDouble(),
        stock: (m['stock'] as num?)?.toInt() ?? 0,
        minStock: (m['min_stock'] as num?)?.toInt() ?? 0,
        unit: (m['unit'] as String?) ?? 'pcs',
        visibleOnWeb: (m['visible_on_web'] as bool?) ?? true,
        active: (m['active'] as bool?) ?? true,
      );
}

class DashData {
  DashData({
    required this.bills,
    required this.sale,
    required this.cash,
    required this.online,
    required this.udhar,
    required this.pendingOrders,
    required this.lowStock,
    required this.totalDue,
    required this.dueCustomers,
    required this.overdue,
    required this.chart, this.extra=const {},
  });
  final int bills;
  final double sale;
  final double cash;
  final double online;
  final double udhar;
  final int pendingOrders;
  final int lowStock;
  final double totalDue;
  final int dueCustomers;
  final int overdue;
  final List chart;
  final Map extra;
}
