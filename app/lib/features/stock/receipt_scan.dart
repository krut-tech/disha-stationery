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

/// OCR engines may return each column as its own block.
String readRows(RecognizedText page){
  final lines=[for(final block in page.blocks)...block.lines]
    ..sort((a,b)=>a.boundingBox.center.dy.compareTo(b.boundingBox.center.dy));
  final rows=<List<TextLine>>[];
  for(final line in lines){
    final box=line.boundingBox;
    if(rows.isEmpty || (rows.last.first.boundingBox.center.dy-box.center.dy).abs()>
        (rows.last.first.boundingBox.height+box.height)*.25){
      rows.add([]);
    }
    rows.last.add(line);
  }
  return rows.map((row){
    row.sort((a,b)=>a.boundingBox.left.compareTo(b.boundingBox.left));
    return row.map((l)=>l.text).join(' ');
  }).join('\n');
}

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
      Future<void> read(String path)async{
        if(recognizer==null){
          final result=await const MethodChannel('disha/gujarati').invokeMethod<String>('read',path);
          pages.add(result??'');
          return;
        }
        final result=await recognizer.processImage(InputImage.fromFilePath(path));
        pages.add(readRows(result));
      }
      try{
        if(source!=null){
          await read(file.path);
        }else{
          final dir=await Directory.systemTemp.createTemp('receipt-');
          try{
            final image=File('${dir.path}/page.png');
            await for(final page in Printing.raster(await file.readAsBytes(),dpi:165)){
              if(pages.length>=8||page.width*page.height>16000000)throw FormatException();
              await image.writeAsBytes(await page.toPng());
              await read(image.path);
            }
          }finally{await dir.delete(recursive:true);}
        }
      }finally{await recognizer?.close();}
      if(!mounted)return;
      final receipt=pages.join('\n').trim();
      if(receipt.isEmpty)throw StateError('Empty');
      text.text=[if(text.text.trim().isNotEmpty)text.text.trim(),receipt].join('\n');
    }catch(e){
      if(mounted)setState(()=>error=tr(e is FormatException?'Receipt too large':'Scan failed'));
    }finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> review()async{
    final parsed=ParsedReceipt(text.text,widget.products);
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
