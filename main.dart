import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:share_plus/share_plus.dart';

void main() {
  runApp(const DataCollectorApp());
}

class DataCollectorApp extends StatelessWidget {
  const DataCollectorApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'نموذج إدخال البيانات',
      theme: ThemeData(
        useMaterial3: true,
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
          contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        ),
      ),
      home: const FormScreen(),
    );
  }
}

class GovData {
  final String name;
  final List<DistrictData> districts;
  GovData(this.name, this.districts);
  factory GovData.fromJson(Map<String, dynamic> j) => GovData(
    j['name'] as String,
    (j['districts'] as List).map((d)=>DistrictData.fromJson(d)).toList()
  );
}

class DistrictData {
  final String name;
  final List<String> subdistricts;
  DistrictData(this.name, this.subdistricts);
  factory DistrictData.fromJson(Map<String, dynamic> j) => DistrictData(
    j['name'] as String,
    (j['subdistricts'] as List).map((s)=> s.toString()).toList()
  );
}

class FormFieldSpec {
  final String label;
  final TextInputType keyboard;
  final bool isDate;
  final List<String>? options; // if not null -> dropdown
  const FormFieldSpec(this.label,{this.keyboard = TextInputType.text, this.isDate=false, this.options});
}

class FormScreen extends StatefulWidget {
  const FormScreen({super.key});
  @override
  State<FormScreen> createState() => _FormScreenState();
}

class _FormScreenState extends State<FormScreen> {
  final _formKey = GlobalKey<FormState>();
  String _status = '';
  File? _lastFile;

  // Static options
  final bloodTypes = const ["A+","A-","B+","B-","AB+","AB-","O+","O-"];
  final maritalStatus = const ["أعزب/عزباء","متزوج/متزوجة","مطلق/مطلقة","أرمل/أرملة"];
  final colleges = const [
    "كلية الطب والعلوم الصحية",
    "كلية الهندسة وتقنية المعلومات",
    "كلية العلوم التطبيقة والانسانية",
    "كلية الاعمال",
    "كلية الشريعة",
    "معهد الجامعة"
  ];
  final levels = const ["المستوى الأول","المستوى الثاني","المستوى الثالث","المستوى الرابع","المستوى الخامس","المستوى السادس"];

  // Controllers for simple text fields
  final Map<String, TextEditingController> _text = {};

  // Cascading selections (birth & residence)
  List<GovData> _govs = [];
  // Birth
  String? bGov; String? bDist; String? bSub;
  // Residence
  String? rGov; String? rDist; String? rSub;

  // Specs with dropdowns
  late final List<FormFieldSpec> specs;

  @override
  void initState() {
    super.initState();
    specs = [
      const FormFieldSpec("الاسم السداسي"),
      const FormFieldSpec("الكنية"),
      const FormFieldSpec("تاريخ الميلاد", isDate: true),
      // birth (governorate/district/sub)
      const FormFieldSpec("القريه/الحاره-الميلاد"),
      const FormFieldSpec("العزله/الحي ـ الميلاد"),
      const FormFieldSpec("المديريه-الميلاد"),
      const FormFieldSpec("المحافظه-الميلاد"),
      // residence
      const FormFieldSpec("القريه/الحاره-السكن"),
      const FormFieldSpec("العزله/الحي-السكن"),
      const FormFieldSpec("المديريه-السكن"),
      const FormFieldSpec("المحافظه-السكن"),
      const FormFieldSpec("ملكيتة-السكن"),
      const FormFieldSpec("رقم البطاقة الشخصية", keyboard: TextInputType.number),
      FormFieldSpec("فصيلة الدم", options: bloodTypes),
      FormFieldSpec("الحالة الاجتماعية", options: maritalStatus),
      const FormFieldSpec("عدد الأولاد-ذكور", keyboard: TextInputType.number),
      const FormFieldSpec("عدد الأولاد-اناث", keyboard: TextInputType.number),
      const FormFieldSpec("عدد من يعول", keyboard: TextInputType.number),
      const FormFieldSpec("مصدر الدخل"),
      const FormFieldSpec("عدد الاخوة ذكور", keyboard: TextInputType.number),
      const FormFieldSpec("رقم الهاتف المحمول", keyboard: TextInputType.phone),
      const FormFieldSpec("رقم هاتف الاب-الأخ", keyboard: TextInputType.phone),
      const FormFieldSpec("رقم هاتف احد الأقارب", keyboard: TextInputType.phone),
      FormFieldSpec("الجامعة", options: colleges),
      FormFieldSpec("الكلية", options: colleges), // يمكن تغييرها لقوائم أخرى لاحقاً
      const FormFieldSpec("التخصص"),
      FormFieldSpec("المستوى", options: levels),
      const FormFieldSpec("الرقم الاكاديمي", keyboard: TextInputType.number),
      const FormFieldSpec("العمل الحالي"),
      const FormFieldSpec("مكان العمل"),
      const FormFieldSpec("الحالة الصحية"),
      const FormFieldSpec("الخبرات والمهارات"),
      const FormFieldSpec("مدة الممارسة"),
      const FormFieldSpec("نسبة الاجادة", keyboard: TextInputType.number),
      const FormFieldSpec("المجالات والاعمال التي بامكانك ان تعمل بها حسب الخبرة والميول"),
      const FormFieldSpec("نوع الدورة(مهارية-دينية-تخصصية)       مكان اقامتها    مدتها"),
      const FormFieldSpec("تاريخها", isDate: true),
      const FormFieldSpec("نسبة الاستعداد في أي عمل وفي أي مكان", keyboard: TextInputType.number),
      const FormFieldSpec("الاستعداد للتفرغ للدورة"),
    ];

    for (final s in specs) {
      if (s.options == null && !s.isDate) {
        _text[s.label] = TextEditingController();
      }
    }
    _loadAdmin();
  }

  Future<void> _loadAdmin() async {
    final raw = await rootBundle.loadString('assets/admin_yemen.json');
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final g = (j['governorates'] as List).map((x)=>GovData.fromJson(x)).toList();
    setState(() {
      _govs = g;
    });
  }

  @override
  void dispose() {
    for (final c in _text.values) { c.dispose(); }
    super.dispose();
  }

  Future<void> _pickDate(String label) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      firstDate: DateTime(1950),
      lastDate: DateTime(now.year + 1),
      initialDate: now,
      locale: const Locale('ar',''),
    );
    if (picked != null) {
      _text[label] = TextEditingController(text: DateFormat('yyyy-MM-dd').format(picked));
      setState((){});
    }
  }

  Future<Directory> _getAppDir() async {
    final dir = await getExternalStorageDirectory();
    return dir ?? await getApplicationDocumentsDirectory();
  }

  String _valOrSel(String label) {
    // Handle special cascade fields: birth/residence gov/dist/sub
    switch(label){
      case "المحافظه-الميلاد": return bGov ?? '';
      case "المديريه-الميلاد": return bDist ?? '';
      case "العزله/الحي ـ الميلاد": return bSub ?? '';
      case "المحافظه-السكن": return rGov ?? '';
      case "المديريه-السكن": return rDist ?? '';
      case "العزله/الحي-السكن": return rSub ?? '';
      default:
        final c = _text[label];
        return c?.text.trim() ?? '';
    }
  }

  Future<void> _saveCSV() async {
    // Simple required validation
    for (final s in specs) {
      if ((s.options == null && !s.isDate && (_text[s.label]?.text.trim().isEmpty ?? true))
          || (s.isDate && _text[s.label]?.text.trim().isEmpty == true)) {
        // Skip validation for cascade because they handled separately
        final isCascade = [
          "المحافظه-الميلاد","المديريه-الميلاد","العزله/الحي ـ الميلاد",
          "المحافظه-السكن","المديريه-السكن","العزله/الحي-السكن"
        ].contains(s.label);
        if (isCascade) continue;
      }
    }

    // Build CSV
    String escape(String input) {
      final needsQuotes = input.contains(',') || input.contains('"') || input.contains('\n');
      final out = input.replaceAll('"','""');
      return needsQuotes ? '"$out"' : out;
    }
    final headers = specs.map((s)=>s.label).toList();
    final values = headers.map(_valOrSel).map(escape).toList();

    final dir = await _getAppDir();
    final fileName = 'record_${DateFormat("yyyyMMdd_HHmmss").format(DateTime.now())}.csv';
    final file = File('${dir.path}/$fileName');
    await file.writeAsString(headers.join(',')+'\n'+values.join(',')+'\n', flush: true);

    setState(() {
      _lastFile = file;
      _status = 'تم الحفظ: ${file.path}';
    });

    // Clear text fields
    for (final k in _text.keys) { _text[k]!.clear(); }
    // Clear selections
    bGov=null; bDist=null; bSub=null; rGov=null; rDist=null; rSub=null;
  }

  Future<void> _shareLast() async {
    if (_lastFile == null || !await _lastFile!.exists()) {
      setState(()=>_status='لا يوجد ملف محفوظ للمشاركة بعد.');
      return;
    }
    await Share.shareXFiles([XFile(_lastFile!.path)], text: 'سجل بيانات جاهز للرفع.');
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('نموذج إدخال (بدون إنترنت)')),
        body: _govs.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    ..._buildFields(),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: _saveCSV,
                            icon: const Icon(Icons.save),
                            label: const Text('حفظ السجل (CSV)'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: _shareLast,
                            icon: const Icon(Icons.share),
                            label: const Text('مشاركة آخر ملف'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(_status, style: const TextStyle(color: Colors.green)),
                  ],
                ),
              ),
      ),
    );
  }

  List<Widget> _buildFields() {
    final widgets = <Widget>[];

    for (final s in specs) {
      if (s.label == "المحافظه-الميلاد") {
        widgets.add(_dropdownGov(label: "المحافظه-الميلاد", isBirth: true));
      } else if (s.label == "المديريه-الميلاد") {
        widgets.add(_dropdownDistrict(label: "المديريه-الميلاد", isBirth: true));
      } else if (s.label == "العزله/الحي ـ الميلاد") {
        widgets.add(_dropdownSub(label: "العزله/الحي ـ الميلاد", isBirth: true));
      } else if (s.label == "المحافظه-السكن") {
        widgets.add(_dropdownGov(label: "المحافظه-السكن", isBirth: false));
      } else if (s.label == "المديريه-السكن") {
        widgets.add(_dropdownDistrict(label: "المديريه-السكن", isBirth: false));
      } else if (s.label == "العزله/الحي-السكن") {
        widgets.add(_dropdownSub(label: "العزله/الحي-السكن", isBirth: false));
      } else if (s.isDate) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextFormField(
            controller: _text[s.label],
            readOnly: true,
            decoration: InputDecoration(
              labelText: s.label,
              suffixIcon: IconButton(
                onPressed: () => _pickDate(s.label),
                icon: const Icon(Icons.calendar_today),
              ),
            ),
          ),
        ));
      } else if (s.options != null) {
        widgets.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: DropdownButtonFormField<String>(
            value: null,
            items: s.options!.map((o)=>DropdownMenuItem(value:o, child: Text(o))).toList(),
            decoration: InputDecoration(labelText: s.label),
            onChanged: (val){
              if (val != null) _text[s.label] = TextEditingController(text: val);
            },
          ),
        ));
      } else {
        widgets.add(Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: TextFormField(
            controller: _text[s.label],
            keyboardType: s.keyboard,
            decoration: InputDecoration(labelText: s.label),
          ),
        ));
      }
    }
    return widgets;
  }

  Widget _dropdownGov({required String label, required bool isBirth}) {
    final value = isBirth ? bGov : rGov;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<String>(
        value: value,
        items: _govs.map((g)=>DropdownMenuItem(value:g.name, child: Text(g.name))).toList(),
        decoration: InputDecoration(labelText: label),
        onChanged: (val){
          setState(() {
            if (isBirth) { bGov = val; bDist=null; bSub=null; }
            else { rGov = val; rDist=null; rSub=null; }
          });
        },
      ),
    );
  }

  Widget _dropdownDistrict({required String label, required bool isBirth}) {
    final govName = isBirth ? bGov : rGov;
    final gov = _govs.firstWhere((g)=>g.name==govName, orElse: ()=>GovData('',[]));
    final dList = gov.districts.map((d)=>d.name).toList();
    final value = isBirth ? bDist : rDist;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<String>(
        value: value,
        items: dList.map((d)=>DropdownMenuItem(value:d, child: Text(d))).toList(),
        decoration: InputDecoration(labelText: label),
        onChanged: (val){
          setState(() {
            if (isBirth) { bDist = val; bSub=null; }
            else { rDist = val; rSub=null; }
          });
        },
      ),
    );
  }

  Widget _dropdownSub({required String label, required bool isBirth}) {
    final govName = isBirth ? bGov : rGov;
    final distName = isBirth ? bDist : rDist;
    final gov = _govs.firstWhere((g)=>g.name==govName, orElse: ()=>GovData('',[]));
    final dist = gov.districts.firstWhere((d)=>d.name==distName, orElse: ()=>DistrictData('',[]));
    final subs = dist.subdistricts;
    final value = isBirth ? bSub : rSub;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: DropdownButtonFormField<String>(
        value: value,
        items: subs.map((s)=>DropdownMenuItem(value:s, child: Text(s))).toList(),
        decoration: InputDecoration(labelText: label),
        onChanged: (val){
          setState(() {
            if (isBirth) { bSub = val; }
            else { rSub = val; }
          });
        },
      ),
    );
  }
}