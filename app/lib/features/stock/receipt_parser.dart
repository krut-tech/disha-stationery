import '../../data/models.dart';
import 'receipt_table.dart';

String normalized(String s)=>s.toLowerCase().replaceAll(RegExp(r'[\s._-]+'),'');
String suggestedCategory(String name){
  final v=name.toLowerCase();
  const groups={
    'Notebooks':['notebook','note book','register','diary','कॉपी','नोटबुक','નોટબુક'],
    'Sharpeners':['sharpener','शार्पनर','સંચો'],
    'Erasers':['eraser','rubber','रबर','રબર'],
    'Pencils':['pencil','पेंसिल','પેન્સિલ'],
    'Markers':['marker','highlighter','मार्कर','માર્કર'],
    'Pens':['pen','पेन','પેન'],
    'Adhesives':['glue','fevicol','adhesive','गोंद','ગુંદર'],
    'Paper & Sheets':['paper','sheet','कागज','કાગળ'],
    'Files':['folder','file','फाइल','ફાઇલ'],
  };
  for(final g in groups.entries){
    for(final word in g.value){
      if(RegExp('^[a-z]').hasMatch(word)
          ?RegExp('(^|[^a-z])'+word+r's?([^a-z]|$)').hasMatch(v)
          :v.contains(word))return g.key;
    }
  }
  return '';
}

/// The shop's own category for a new item, so "Pens" does not sit beside "PEN".
/// Order: category named in the item, then its kind (pen, book...), then where
/// products starting with the same word already are, then a new suggestion.
String pickCategory(String name,List<Product> products,List<Category> categories){
  String key(String s)=>normalized(s).replaceAll(RegExp(r's$'),'');
  List<String> words(String s)=>s.toLowerCase().split(RegExp(r'[^a-z0-9\u0900-\u097f\u0a80-\u0aff]+'))
      .where((w)=>w.isNotEmpty).toList();
  final own={for(final w in words(name))key(w)};
  for(final c in categories){
    if(own.contains(key(c.name)))return c.name;
  }
  final suggested=suggestedCategory(name);
  const sameAs={'Notebooks':['notebook','book','copy'],'Paper & Sheets':['paper','sheet','paper&sheet']};
  if(suggested.isNotEmpty){
    final keys=sameAs[suggested]??[key(suggested)];
    for(final k in keys){
      for(final c in categories){
        if(key(c.name)==k)return c.name;
      }
    }
  }
  final first=words(name).firstOrNull;
  if(suggested.isEmpty&&first!=null&&first.length>=2){
    final counts=<String,int>{};
    var total=0;
    for(final p in products){
      if(p.categoryId==null||words(p.name).firstOrNull!=first)continue;
      counts[p.categoryId!]=(counts[p.categoryId!]??0)+1;
      total++;
    }
    for(final c in categories){
      if((counts[c.id]??0)*3>=total*2&&total>0)return c.name;
    }
  }
  return suggested;
}

const looseUnits=['Ream','Bundle','Set','Roll','Sheet'];
const receiptUnits=['Piece','Packet','Dozen','Box',...looseUnits];
class ReceiptLine {
  ReceiptLine(this.name,{this.quantity='',this.price='',this.pack='Piece',this.source='',
      this.hsn='',this.tax='',this.barcode=''}){
    category=suggestedCategory(name);
    brand=RegExp(r'^(doms|classmate|apsara|cello|nataraj|camlin|reynolds|fevicol)\b',caseSensitive:false)
        .firstMatch(name)?.group(0)??'';
  }
  final String source;
  String name,quantity,price,pack,hsn,tax,barcode;
  String category='',brand='',retail='',factor='';
  /// Free pieces included in the quantity.
  int free=0;
  /// Printed amount before GST, and whether the row needs a second look.
  double? amount;
  bool doubtful=false;
  Product? product;
  int? get multiplier {
    final p=product;
    if(p!=null&&!p.pieces)return pack.toLowerCase()==p.unit.toLowerCase()?1:null;
    if(p==null&&looseUnits.contains(pack))return 1;
    if(pack=='Piece')return 1;
    if(pack=='Dozen')return 12;
    return p==null?int.tryParse(factor):p.packs[pack];
  }
  int get units=>(int.tryParse(quantity)??0)*(multiplier??0);
  double get cost => (double.tryParse(price)??0)/(multiplier??1);
  void match(List<Product> products){
    final key=normalized(name);
    final matches=products.where((p)=>p.active&&(barcode.isNotEmpty
        ? p.barcode==barcode : normalized(p.name)==key||normalized('${p.brand??''} ${p.name}')==key));
    if(matches.length==1){
      product=matches.first;
      if(pack.toLowerCase()==product!.unit.toLowerCase())pack=product!.unit;
    }
  }
  /// What still has to be filled in before this row can be saved.
  List<String> get missing {
    final n=int.tryParse(quantity)??0;
    final f=multiplier??0;
    final rate=double.tryParse(price)??0;
    final sale=double.tryParse(retail)??0;
    final gst=double.tryParse(tax)??-1;
    final fresh=product==null;
    return [
      if(name.trim().isEmpty)'Product',
      if(n<=0)'Quantity',
      if(f<=0)'Unit',
      if(rate<=0)'Price per selected unit',
      if(fresh&&category.trim().isEmpty)'Category',
      if(fresh&&sale<=0)'Retail price',
      if(fresh&&(gst<0||gst>100))'GST %',
    ];
  }
  bool get valid {
    final n=int.tryParse(quantity)??0;
    final f=multiplier??0;
    final rate=double.tryParse(price)??0;
    final sale=double.tryParse(retail)??0;
    final gst=double.tryParse(tax)??-1;
    final decimal=RegExp(r'^\d+(\.\d{1,2})?$');
    return name.trim().isNotEmpty&&n>0&&n<=1000000&&f>0&&f<=1000000&&
      units<=2147483647&&rate>0&&rate<=99999999.99&&cost>=.005&&decimal.hasMatch(price)&&
      (product!=null||(category.trim().isNotEmpty&&sale>0&&sale<=99999999.99&&
      decimal.hasMatch(retail)&&gst>=0&&gst<=100&&decimal.hasMatch(tax)));
  }
  Map<String,dynamic> payload(){
    if(!valid)throw StateError('Check receipt');
    final p=product;
    return {
      if(p==null&&barcode.isNotEmpty)'barcode':barcode,
      'name':p?.name??name.trim(),'quantity':int.parse(quantity),'price':double.parse(price),
      'pack':pack,'factor':multiplier,
      if(p!=null)...{'id':p.id,'unit':p.unit,'stock':p.stock,'oldCost':p.purchasePrice}
      else ...{'category':category.trim(),'brand':brand.trim(),'hsn':hsn.trim(),
        'tax':double.parse(tax),'retail':double.parse(retail)},
    };
  }
}

class ParsedReceipt {
  String supplier='',invoice='',date='';
  final items=<ReceiptLine>[];
  final skipped=<String>[];
  static final _summary=RegExp(
    r'\b(?:rupees?|in words|grand total|round off|taxable amount|central tax|state/ut tax|authori[sz]ed signatory|debit memo|tax invoice)\b|'
    r'\b(?:hundred|thousand|lakh|crore|million|paise)\b.*\bonly\b|'
    r'रुपये|रुपए|मात्र|રૂપિયા|શબ્દોમાં|માત્ર',
    caseSensitive:false);
  static final _row=RegExp(
    r'^(.+?)\s+(\d+)(?:\.0+)?(?:\s*(pcs?|pieces?|nos?|pkts?|packets?|packs?|box(?:es)?|doz(?:en)?s?|dzns?|reams?|bundles?|sets?|rolls?|sheets?|રીમ|બંડલ|સેટ|રોલ|શીટ|રીલ|नग|रीम|बंडल|सेट|रोल|शीट|डिब्बा|पैकेट|दर्जन|નંગ|બોક્સ|પેકેટ|ડઝન)\.?\s*|\s+)(?:[x×@]\s*)?(\d+(?:\.\d{1,2})?)(?:\s+(\d+(?:\.\d{1,2})?))?$',
    caseSensitive:false);
  static String _digits(String s)=>s.replaceAllMapped(RegExp('[०-९૦-૯]'),(m)=>
    (m[0]!.codeUnitAt(0)-(m[0]!.codeUnitAt(0)>=0xae6?0xae6:0x966)).toString());

  /// Total before GST as printed on the bill, when it was read.
  double? billTaxable;

  /// Rows read from the columns of a printed invoice.
  ParsedReceipt.fromTables(List<ParsedTable> pages,List<Product> catalog){
    for(final page in pages){
      if(supplier.isEmpty)supplier=page.supplier;
      if(invoice.isEmpty)invoice=page.invoice;
      if(date.isEmpty)date=page.date;
      billTaxable=page.billTaxable??billTaxable;
      for(final row in page.rows){
        final cost=row.cost;
        String number(double? v)=>v==null?'':v==v.roundToDouble()?'${v.round()}':'$v';
        final item=ReceiptLine(row.name,
          quantity:row.units>0?'${row.units}':'',
          price:cost==null||cost<.005?'':cost.toStringAsFixed(2),
          hsn:row.hsn,tax:number(row.tax));
        item.free=row.free.round();
        item.amount=row.amount;
        item.doubtful=row.doubtful;
        item.retail=number(row.mrp);
        item.match(catalog);
        // Bill quantities are pieces; anything else must be checked by hand.
        if(item.product!=null&&!item.product!.pieces)item.doubtful=true;
        items.add(item);
      }
    }
  }

  ParsedReceipt(String input,List<Product> catalog){
    for(final original in input.split('\n')){
      var v=_digits(original).replaceAll(RegExp(r'₹|\bRs\.?\s*|\bINR\b',caseSensitive:false),' ')
          .replaceAll(RegExp(r'(?<=\d),(?=\d{3}\b)'),'').replaceAll(RegExp(r'[\s|]+'),' ').trim();
      if(v.isEmpty)continue;
      final inv=RegExp(r'(?:invoice|bill|बिल|બિલ)\s*(?:no\.?|number|नं\.?|નં\.?|#|:)\s*[:#-]?\s*([a-z0-9/_-]+)',caseSensitive:false).firstMatch(v);
      if(inv!=null)invoice=inv[1]!;
      final day=RegExp(r'\b(\d{1,2})[./-](\d{1,2})[./-](\d{4})\b').firstMatch(v);
      if(day!=null)date='${day[3]}-${day[2]!.padLeft(2,'0')}-${day[1]!.padLeft(2,'0')}';
      if(inv!=null||day!=null)continue;
      if(RegExp(r'^(?:sub\s*total|grand|total|net|tax|round|cgst|sgst|igst|gst|gstin|discount|amount|balance|payment|cash|phone|mobile|qty|description|item name|bill to|ship to|invoice)\b',caseSensitive:false).hasMatch(v)||v.startsWith('कुल')||v.startsWith('કુલ'))continue;
      if(_summary.hasMatch(v)){
        skipped.add(original);
        continue;
      }
      v=v.replaceFirst(RegExp(r'^\d{1,3}[.)]?\s+'),'');
      final code=RegExp(r'^(\d{8,14})\s+').firstMatch(v);
      if(code!=null)v=v.substring(code.end);
      final tax=RegExp(r'\s+(\d+(?:\.\d+)?)\s*%').firstMatch(v);
      if(tax!=null)v=v.replaceRange(tax.start,tax.end,'');
      final match=_row.firstMatch(v);
      if(match==null||!RegExp(r'[a-zA-Z\u0900-\u097f\u0a80-\u0aff]').hasMatch(match[1]!)){
        if(supplier.isEmpty&&items.isEmpty&&!RegExp(r'\d').hasMatch(v)){
          supplier=v.replaceFirst(RegExp(r'^(supplier|vendor|from)\s*:\s*',caseSensitive:false),'');
        }else{skipped.add(original);}
        continue;
      }
      final unit=match[3]?.toLowerCase()??'';
      const localUnits={'રીમ':'Ream','બંડલ':'Bundle','સેટ':'Set','રોલ':'Roll','રીલ':'Roll','શીટ':'Sheet',
        'रीम':'Ream','बंडल':'Bundle','सेट':'Set','रोल':'Roll','शीट':'Sheet'};
      final loose=localUnits[unit]??looseUnits.where((x)=>unit==x.toLowerCase()||unit=='${x.toLowerCase()}s').firstOrNull;
      final pack=loose??(unit.startsWith('box')||unit=='डिब्बा'||unit=='બોક્સ'?'Box':
          unit.startsWith('doz')||unit.startsWith('dzn')||unit=='दर्जन'||unit=='ડઝન'?'Dozen':
          unit.startsWith('pk')||unit.startsWith('pack')||unit=='पैकेट'||unit=='પેકેટ'?'Packet':'Piece');
      var name=match[1]!;
      final hsn=RegExp(r'\s+(?:HSN[: ]*)?(\d{4}|\d{6}|\d{8})$',caseSensitive:false).firstMatch(name);
      if(hsn!=null)name=name.substring(0,hsn.start);
      // An unknown unit can shift the rate and amount into qty and rate.
      if(unit.isEmpty&&RegExp(r'\s\d+\s*[^\d\s]+\s*$').hasMatch(name)&&match[5]==null){
        skipped.add(original);continue;
      }
      // Reject merged numeric columns, even if the last figures fit qty/rate.
      if(RegExp(r'\d+\.\d+\s+\d+\.\d+').hasMatch(name)||
          RegExp(r'\bonly\s*$',caseSensitive:false).hasMatch(name)){
        skipped.add(original);
        continue;
      }
      final total=double.tryParse(match[5]??'');
      final mismatch=total!=null&&((int.tryParse(match[2]!)??0)*double.parse(match[4]!)-total).abs()>.01;
      final item=ReceiptLine(name,source:original,quantity:match[2]!,price:mismatch?'':match[4]!,
        tax:tax?[1]??'',pack:pack,hsn:hsn?[1]??'',barcode:code?[1]??'');
      item.match(catalog);
      items.add(item);
    }
  }
}
