import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';

import '../services/ali_connector_bridge.dart';

class AliConnectorPage extends StatefulWidget {
  const AliConnectorPage({super.key});

  @override
  State<AliConnectorPage> createState() => _AliConnectorPageState();
}

class _AliConnectorPageState extends State<AliConnectorPage> {
  final _bridge = AliConnectorBridge.instance;
  StreamSubscription<Map<String, dynamic>>? _subscription;
  bool _connecting = false;
  bool _connected = false;
  String? _message;
  List<Map<String, dynamic>> _tools = const [];
  Map<String, dynamic>? _approval;

  @override
  void initState() {
    super.initState();
    _subscription = _bridge.events.listen(_onEvent, onError: (_) {
      if (mounted) setState(() => _message = 'تعذّر استقبال تحديثات محرك الربط');
    });
    _refreshStatus();
  }

  Future<void> _refreshStatus() async {
    try {
      final connected = await _bridge.isConnected;
      if (mounted) setState(() => _connected = connected);
    } catch (_) {
      if (mounted) setState(() => _connected = false);
    }
  }

  void _onEvent(Map<String, dynamic> event) {
    if (!mounted) return;
    final type = event['type']?.toString();
    final payload = event['payload']?.toString();
    setState(() {
      if (type == 'connection') {
        _connected = payload == 'connected';
        _message = switch (payload) {
          'connected' => 'تم الاتصال بمحرك Ali Connector',
          'disconnected' => 'انقطع الاتصال بمحرك Ali Connector',
          'binding' => 'تم العثور على الخدمة، جارٍ التحقق من صلاحية الاتصال…',
          'rejected' => 'رفض المحرك الاتصال: تحقق من هوية نسخة QX المسموح بها',
          _ => 'تعذّر إنشاء الاتصال بمحرك الربط',
        };
      } else if (type == 'status') {
        _connected = true;
        _message = payload ?? 'محرك الربط متصل';
      } else if (type == 'catalog' && payload != null) {
        try {
          final decoded = jsonDecode(payload);
          final connectors = decoded is List
              ? decoded.whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList()
              : const <Map<String, dynamic>>[];
          _tools = [
            for (final connector in connectors)
              if (connector['operations'] is List)
                for (final operation in connector['operations'] as List)
                  if (operation is Map)
                    <String, dynamic>{
                      ...Map<String, dynamic>.from(operation),
                      'connectorId': connector['connectorId'],
                      'connectorName': connector['name'],
                    },
          ];
        } catch (_) {
          _message = 'وصلت قائمة أدوات بصيغة غير مفهومة';
        }
      } else if (type == 'approval' && payload != null) {
        try {
          final decoded = jsonDecode(payload);
          _approval = decoded is Map ? Map<String, dynamic>.from(decoded) : null;
        } catch (_) {
          _approval = null;
        }
      } else if (type == 'approval' && payload == null) {
        _approval = null;
      }
    });
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _message = null;
    });
    try {
      final bound = await _bridge.connect();
      if (!mounted) return;
      if (!bound) {
        setState(() => _message = 'تطبيق Ali Connector غير مثبت أو خدمة الربط غير متاحة');
      } else {
        setState(() => _message = 'جارٍ إكمال الاتصال بمحرك الربط…');
      }
    } catch (_) {
      if (mounted) setState(() => _message = 'تعذّر الاتصال. تأكد من تثبيت Ali Connector');
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _disconnect() async {
    try {
      await _bridge.disconnect();
      if (mounted) setState(() {
        _connected = false;
        _message = 'تم فصل الاتصال فقط؛ لم تُحذف بيانات أو إعدادات';
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'تعذّر فصل الاتصال');
    }
  }

  Future<void> _executeTool(Map<String, dynamic> tool) async {
    final connectorId = (tool['connectorId'] ?? tool['connector_id'])?.toString();
    final operationId = (tool['operationId'] ?? tool['operation_id'] ?? tool['id'])?.toString();
    if (connectorId == null || connectorId.isEmpty || operationId == null || operationId.isEmpty) {
      setState(() => _message = 'بيانات تنفيذ الأداة غير مكتملة؛ لم يُرسل أي طلب');
      return;
    }

    var input = <String, dynamic>{};
    final schema = tool['inputSchema'];
    final properties = schema is Map ? schema['properties'] : null;
    if (properties is Map && properties.isNotEmpty) {
      final controller = TextEditingController(text: '{}');
      final raw = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('مدخلات الأداة: $operationId'),
          content: TextField(
            controller: controller,
            minLines: 3,
            maxLines: 8,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'بيانات JSON',
              hintText: '{ }',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, controller.text),
              child: const Text('متابعة'),
            ),
          ],
        ),
      );
      controller.dispose();
      if (raw == null) return;
      try {
        final decodedInput = jsonDecode(raw);
        if (decodedInput is! Map) throw const FormatException('Expected a JSON object');
        input = Map<String, dynamic>.from(decodedInput);
      } catch (_) {
        if (mounted) setState(() => _message = 'بيانات JSON غير صالحة؛ لم يُرسل أي طلب');
        return;
      }
    }

    try {
      final result = await _bridge.executeTool(
        connectorId: connectorId,
        operationId: operationId,
        input: input,
      );
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('نتيجة تنفيذ الأداة'),
          content: SingleChildScrollView(child: SelectableText(result)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('إغلاق')),
          ],
        ),
      );
    } catch (error) {
      if (mounted) setState(() => _message = 'فشل تنفيذ الأداة: $error');
    }
  }

  Future<void> _resolveApproval(bool approved) async {
    final item = _approval;
    final id = item?['requestId']?.toString() ??
        item?['id']?.toString() ??
        item?['approvalId']?.toString();
    if (id == null || id.isEmpty) {
      setState(() => _message = 'طلب الموافقة لا يحتوي على معرّف صالح');
      return;
    }
    try {
      await _bridge.resolveApproval(requestId: id, approved: approved);
      if (!mounted) return;
      setState(() {
        _approval = null;
        _message = approved ? 'أُرسلت الموافقة إلى المحرك' : 'أُرسل الرفض إلى المحرك';
      });
    } catch (_) {
      if (mounted) setState(() => _message = 'تعذّر إرسال قرار الموافقة');
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFF0B0D13),
        appBar: AppBar(
          title: const Text('Ali Connector / الربط الخارجي'),
          backgroundColor: const Color(0xFF0B0D13),
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              color: const Color(0xFF151923),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      const Icon(Icons.hub_rounded, color: Color(0xFF25B99A), size: 30),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('محرك الربط المستقل', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800))),
                      Icon(_connected ? Icons.check_circle : Icons.link_off,
                          color: _connected ? const Color(0xFF25B99A) : Colors.orangeAccent),
                    ]),
                    const SizedBox(height: 8),
                    Text(
                      _connected ? 'متصل بالتطبيق المستقل' : 'غير متصل — تطبيق Ali Connector يعمل بشكل مستقل',
                      style: const TextStyle(color: Color(0xFFB4B7C7)),
                    ),
                    const SizedBox(height: 14),
                    Row(children: [
                      Expanded(child: FilledButton.icon(
                        onPressed: _connecting || _connected ? null : _connect,
                        icon: _connecting
                            ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.link),
                        label: Text(_connecting ? 'جارٍ الاتصال' : 'اتصال'),
                      )),
                      const SizedBox(width: 10),
                      Expanded(child: OutlinedButton.icon(
                        onPressed: _connected ? _disconnect : null,
                        icon: const Icon(Icons.link_off),
                        label: const Text('فصل الاتصال'),
                      )),
                    ]),
                    if (_message != null) ...[
                      const SizedBox(height: 12),
                      Text(_message!, style: const TextStyle(color: Color(0xFFAA9FFF))),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            Card(
              color: const Color(0xFF151923),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('الخدمات والأدوات المتاحة', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                  const SizedBox(height: 8),
                  if (!_connected)
                    const Text('اتصل بالمحرك لعرض الأدوات التي يعلن عنها.', style: TextStyle(color: Color(0xFF9DA2B4)))
                  else if (_tools.isEmpty)
                    const Text('لم تصل قائمة أدوات بعد.', style: TextStyle(color: Color(0xFF9DA2B4)))
                  else
                    for (final tool in _tools)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.extension_rounded, color: Color(0xFF25B99A)),
                        title: Text((tool['name'] ?? tool['title'] ?? tool['id'] ?? 'أداة').toString()),
                        subtitle: Text([
                          if ((tool['description'] ?? '').toString().isNotEmpty)
                            tool['description'].toString(),
                          (tool['connectorName'] ?? tool['connectorId'] ?? '').toString(),
                          if ((tool['access'] ?? '').toString().isNotEmpty)
                            'الصلاحية: ${tool['access']}',
                        ].where((part) => part.isNotEmpty).join(' • ')),
                        trailing: IconButton(
                          tooltip: 'تشغيل الأداة',
                          icon: const Icon(Icons.play_circle_outline, color: Color(0xFF25B99A)),
                          onPressed: () => _executeTool(tool),
                        ),
                      ),
                ]),
              ),
            ),
            if (_approval != null) ...[
              const SizedBox(height: 14),
              Card(
                color: const Color(0xFF29234F),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Text('طلب موافقة معلّق', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
                    const SizedBox(height: 8),
                    Text((_approval!['description'] ?? _approval!['operation'] ?? _approval!['message'] ?? 'المحرك ينتظر قرارك').toString()),
                    const SizedBox(height: 12),
                    Row(children: [
                      Expanded(child: FilledButton(
                        onPressed: () => _resolveApproval(true),
                        child: const Text('موافقة'),
                      )),
                      const SizedBox(width: 10),
                      Expanded(child: OutlinedButton(
                        onPressed: () => _resolveApproval(false),
                        child: const Text('رفض'),
                      )),
                    ]),
                  ]),
                ),
              ),
            ],
            const SizedBox(height: 12),
            const Text(
              'QX يتصل بخدمة مستقلة. حذف Ali Connector لا يحذف مشاريع QX، وفصل الاتصال لا يحذف بيانات أي من التطبيقين.',
              style: TextStyle(color: Color(0xFF85899B), height: 1.5),
            ),
          ],
        ),
      );
}
