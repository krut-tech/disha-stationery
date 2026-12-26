import 'dart:ui' as ui;
import 'dart:math' show pi,atan2;
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_selector/file_selector.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:printing/printing.dart';
import '../../core/language.dart';
import '../../core/outline_icon.dart';
import '../../data/models.dart';
import 'receipt_parser.dart';
import 'receipt_review.dart';
import 'receipt_table.dart';

typedef ReceiptCell=({String text,Rect box});

/// Rebuild rows from OCR coordinates. A sideways photo can still give legible
/// words, but sorting on the original Y axis mixes prices across products.
String receiptRows(List<ReceiptCell> cells){
  String assemble(int rotation){
    final ordered=<ReceiptCell>[];
    for(final cell in cells){
      final b=cell.box;
      final box=switch(rotation){
        1=>Rect.fromLTRB(-b.bottom,b.left,-b.top,b.right),
        -1=>Rect.fromLTRB(b.top,-b.right,b.bottom,-b.left),
        _=>b,
      };
      ordered.add((text:cell.text,box:box));
    }
    ordered.sort((a,b)=>a.box.center.dy.compareTo(b.box.center.dy));
    final rows=<List<ReceiptCell>>[];
    for(final cell in ordered){
      final box=cell.box;
      if(rows.isEmpty || (rows.last.first.box.center.dy-box.center.dy).abs()>
          (rows.last.first.box.height+box.height)*.25){
        rows.add([]);
      }
      rows.last.add(cell);
    }
    return rows.map((row){
      row.sort((a,b)=>a.box.left.compareTo(b.box.left));
      return row.map((l)=>l.text).join(' ');
    }).join('\n');
  }

  final words=cells.where((c)=>c.text.trim().length>=3).toList();
  if(words.length<2||words.where((c)=>c.box.height>1.4*c.box.width).length*2<=words.length){
    return assemble(0);
  }
  final left=assemble(-1),right=assemble(1);
  int score(String text){
    final parsed=ParsedReceipt(text,[]);
    return parsed.items.where((item)=>item.price.isNotEmpty).length*3+
      (parsed.invoice.isEmpty?0:1);
  }
  final a=score(left),b=score(right);
  // Never use the original mixed columns as stock rows when direction is unclear.
  return a==b?cells.map((c)=>c.text).join('\n'):a>b?left:right;
}

/// Every OCR word with its position, for reading invoice columns.
List<OcrWord> readWords(RecognizedText page)=>[
  for(final block in page.blocks)for(final line in block.lines)
    for(final word in line.elements)
      OcrWord(word.text,word.boundingBox.center.dx,word.boundingBox.center.dy,
        word.boundingBox.width,word.boundingBox.height,
        word.cornerPoints.length<2?0:atan2(
          (word.cornerPoints[1].y-word.cornerPoints[0].y).toDouble(),
          (word.cornerPoints[1].x-word.cornerPoints[0].x).toDouble())),
];

String readRows(RecognizedText page)=>receiptRows([
  for(final block in page.blocks)for(final line in block.lines)
    (text:line.text,box:line.boundingBox),
]);

class ReceiptScan extends StatefulWidget{
  const ReceiptScan(this.products,this.categories,{super.key});
  final List<Product> products;
  final List<Category> categories;
  @override
  State<ReceiptScan> createState()=>_ScanState();
}
class _ScanState extends State<ReceiptScan>{
  final text=TextEditingController();
  bool busy=false;
  String script=language.value;
  String? error;
  @override
  void dispose(){text.dispose();super.dispose();}

  Future<int?> preview(String path){
    var turns=0;
    return showDialog<int>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(_,update)=>AlertDialog(
        insetPadding:const EdgeInsets.all(12),
        title:Text(tr('Check bill orientation')),
        content:SizedBox(width:480,height:MediaQuery.sizeOf(ctx).height*.43,
          child:InteractiveViewer(child:RotatedBox(quarterTurns:turns,
            child:Image.file(File(path),cacheWidth:900,fit:BoxFit.contain)))),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx),child:Text(tr('Cancel'))),
          IconButton(tooltip:tr('Rotate left'),onPressed:()=>update(()=>turns=(turns+3)%4),
            icon:const Icon(Icons.rotate_left)),
          IconButton(tooltip:tr('Rotate right'),onPressed:()=>update(()=>turns=(turns+1)%4),
            icon:const Icon(Icons.rotate_right)),
          FilledButton(onPressed:()=>Navigator.pop(ctx,turns),child:Text(tr('Scan'))),
        ])));
  }

  Future<void> readPhoto(String path,int turns,Future<void> Function(String) read)async{
    if(turns==0)return read(path);
    final codec=await ui.instantiateImageCodec(await File(path).readAsBytes());
    final dir=await Directory.systemTemp.createTemp('receipt-');
    try{
      final source=(await codec.getNextFrame()).image;
      try{
        final w=turns.isOdd?source.height:source.width;
        final h=turns.isOdd?source.width:source.height;
        final recorder=ui.PictureRecorder();
        ui.Canvas(recorder)
          ..translate(w/2,h/2)
          ..rotate(turns*pi/2)
          ..drawImage(source,Offset(-source.width/2,-source.height/2),Paint());
        final picture=recorder.endRecording();
        try{
          final rotated=await picture.toImage(w,h);
          try{
            final bytes=await rotated.toByteData(format:ui.ImageByteFormat.png);
            if(bytes==null)throw StateError('Image conversion failed');
            final image=await File('${dir.path}/bill.png').writeAsBytes(bytes.buffer.asUint8List());
            await read(image.path);
          }finally{rotated.dispose();}
        }finally{picture.dispose();}
      }finally{source.dispose();}
    }finally{codec.dispose();await dir.delete(recursive:true);}
  }

  Future<void> scan(ImageSource? source)async{
    if(busy)return;
    setState((){busy=true;error=null;});
    try{
      final file=source==null?await openFile(acceptedTypeGroups:[const XTypeGroup(
        label:'PDF',extensions:['pdf'],mimeTypes:['application/pdf'])]):
        await ImagePicker().pickImage(source:source,maxWidth:2800,maxHeight:3600,imageQuality:95);
      if(file==null)return;
      if(await file.length()>15000000)throw FormatException();
      final recognizer=script=='gu'?null:TextRecognizer(script:script=='hi'?TextRecognitionScript.devanagiri:TextRecognitionScript.latin);
      final pages=<String>[];
      final tables=<ParsedTable>[];
      ParsedTable? latest;
      Future<void> read(String path)async{
        if(recognizer==null){
          final result=await const MethodChannel('disha/gujarati').invokeMethod<String>('read',path);
          pages.add(result??'');
          return;
        }
        final result=await recognizer.processImage(InputImage.fromFilePath(path));
        latest=parseTable(readWords(result));
        pages.add(readRows(result));
      }
      try{
        if(source!=null){
          if(!mounted)return;
          // The Gujarati reader gives no word positions, so it is turned by hand.
          final turns=recognizer==null?await preview(file.path):0;
          if(turns==null||!mounted)return;
          await readPhoto(file.path,turns,read);
          final first=latest;
          if(first!=null&&first.turns!=0){
            // Read once more upright; keep whichever reading is better.
            await readPhoto(file.path,first.turns,read);
            final second=latest;
            final better=second!=null&&second.score>first.score;
            tables.add(better?second:first);
            pages.removeAt(better?0:1);
          }else if(first!=null){
            tables.add(first);
          }
        }else{
          final dir=await Directory.systemTemp.createTemp('receipt-');
          try{
            final image=File('${dir.path}/page.png');
            await for(final page in Printing.raster(await file.readAsBytes(),dpi:165)){
              if(pages.length>=8||page.width*page.height>16000000)throw FormatException();
              await image.writeAsBytes(await page.toPng());
              await read(image.path);
              if(latest!=null)tables.add(latest!);
            }
          }finally{await dir.delete(recursive:true);}
        }
      }finally{await recognizer?.close();}
      if(!mounted)return;
      final receipt=pages.join('\n').trim();
      if(receipt.isEmpty)throw StateError('Empty');
      text.text=[if(text.text.trim().isNotEmpty)text.text.trim(),receipt].join('\n');
      // Every page read as a table: go straight to the item list.
      if(tables.length==pages.length){
        await open(ParsedReceipt.fromTables(tables,widget.products));
      }
    }catch(e){
      if(mounted)setState(()=>error=tr(e is FormatException?'Receipt too large':'Scan failed'));
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> review()async{
    if(text.text.trim().isEmpty){setState(()=>error=tr('Scan failed'));return;}
    await open(ParsedReceipt(text.text,widget.products));
  }
  Future<void> open(ParsedReceipt parsed)async{
    if(!mounted)return;
    if(parsed.items.length>150){setState(()=>error=tr('Too many rows'));return;}
    final saved=await Navigator.push<bool>(context,MaterialPageRoute(builder:(_)=>
      ReceiptReview(parsed,widget.products,widget.categories)));
    if(mounted&&saved==true)Navigator.pop(context,true);
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:Text(tr('Scan purchase bill'))),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:760),
      child:ListView(padding:const EdgeInsets.all(18),children:[
        Text(tr('One invoice per import'),style:Theme.of(context).textTheme.titleLarge),
        const SizedBox(height:12),
        if(Platform.isAndroid)...[
          SegmentedButton<String>(segments:const [
            ButtonSegment(value:'en',label:Text('English')),
            ButtonSegment(value:'hi',label:Text('हिन्दी')),
            ButtonSegment(value:'gu',label:Text('ગુજરાતી'))],
            selected:{script},showSelectedIcon:false,onSelectionChanged:busy?null:(v)=>setState(()=>script=v.first)),
          if(script=='gu')Text(tr('First use downloads Gujarati OCR. Images stay on this device.')),
          const SizedBox(height:12),
          Wrap(spacing:8,runSpacing:4,children:[
            for(final mode in [ImageSource.camera,ImageSource.gallery,null])
              OutlinedButton.icon(onPressed:busy?null:()=>scan(mode),
                icon:OutlineIcon(mode==null?Icons.picture_as_pdf_outlined:mode==ImageSource.camera?
                  Icons.qr_code_scanner:Icons.photo_library_outlined),
                label:Text(mode==null?'PDF':tr(mode==ImageSource.camera?'Camera':'Gallery'))),
          ]),
          if(busy)const LinearProgressIndicator(),
        ],
        const SizedBox(height:14),
        Text(tr('Check scanned text')),
        const SizedBox(height:12),
        TextField(controller:text,enabled:!busy,minLines:9,maxLines:18,maxLength:40000,
          decoration:InputDecoration(labelText:tr('Receipt text'),alignLabelWithHint:true,
            hintText:'ABC Stationery\nInvoice No. A-184\n19/12/2026\nDOMS Pencil 2 Box 50 100\nA4 Paper 5 pcs 40 200')),
        if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        FilledButton.icon(onPressed:busy?null:review,icon:const Icon(Icons.arrow_forward),label:Text(tr('Review items'))),
        TextButton(onPressed:busy?null:text.clear,child:Text(tr('Clear text'))),
      ])))));
}
