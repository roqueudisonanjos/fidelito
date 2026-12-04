import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../models/qr_code.dart';
import '../../services/qr_print_service.dart';
import '../../services/qr_service.dart';

class PrintableStaticQrPage extends StatefulWidget {
  const PrintableStaticQrPage({super.key});

  @override
  State<PrintableStaticQrPage> createState() => _PrintableStaticQrPageState();
}

class _PrintableStaticQrPageState extends State<PrintableStaticQrPage> {
  final _supabase = Supabase.instance.client;
  final _qrService = QrService();
  final List<TextEditingController> _pointsControllers = [TextEditingController()];
  bool _loadingCompany = true;
  bool _creating = false;
  bool _printing = false;
  String? _error;
  String _companyName = 'Sua empresa';
  String? _companyLogoUrl;
  List<QrCodeModel> _qrCodes = [];

  @override
  void initState() {
    super.initState();
    _loadCompany();
  }

  @override
  void dispose() {
    for (final controller in _pointsControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadCompany() async {
    try {
      final user = _supabase.auth.currentUser;
      if (user == null) throw Exception('Usuário não autenticado.');
      final company = await _supabase
          .from('companies')
          .select('name, logo_url')
          .eq('owner_id', user.id)
          .eq('active', true)
          .maybeSingle();
      if (company == null) throw Exception('Não encontramos uma empresa ativa para esta conta.');
      if (!mounted) return;
      setState(() {
        _companyName = company['name']?.toString() ?? 'Sua empresa';
        _companyLogoUrl = company['logo_url']?.toString();
        _loadingCompany = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
        _loadingCompany = false;
      });
    }
  }

  void _addPointField() {
    if (_pointsControllers.length >= 4) return;
    setState(() => _pointsControllers.add(TextEditingController()));
  }

  void _removePointField(int index) {
    if (_pointsControllers.length <= 1) return;
    final controller = _pointsControllers.removeAt(index);
    controller.dispose();
    setState(() {});
  }

  Future<void> _generateQrs() async {
    final points = <int>[];
    for (var i = 0; i < _pointsControllers.length; i++) {
      final value = int.tryParse(_pointsControllers[i].text.trim());
      if (value == null || value <= 0 || value > 100000) {
        setState(() => _error = 'Informe uma quantidade válida entre 1 e 100.000 pontos em cada campo.');
        return;
      }
      points.add(value);
    }
    if (points.toSet().length != points.length) {
      setState(() => _error = 'Cada QR Code precisa ter uma quantidade de pontos diferente.');
      return;
    }

    setState(() { _creating = true; _error = null; });
    try {
      final generated = <QrCodeModel>[];
      for (final value in points) {
        generated.add(await _qrService.createStaticQrCodeForPrint(points: value));
      }
      if (!mounted) return;
      setState(() {
        _qrCodes = generated;
        _creating = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _creating = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _printQrs() async {
    if (_qrCodes.isEmpty || _printing) return;
    setState(() => _printing = true);
    try {
      await QrPrintService.printOrSaveQr(
        qrs: _qrCodes,
        companyName: _companyName,
        companyLogoUrl: _companyLogoUrl,
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível abrir a impressão: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _printing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasGenerated = _qrCodes.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('QR Codes para imprimir'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/company'),
        ),
      ),
      body: _loadingCompany
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    const Icon(Icons.qr_code_2_rounded, size: 58),
                    const SizedBox(height: 12),
                    Text('Imprima seus QR Codes de pontos',
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    const Text(
                      'Escolha de 1 a 4 quantidades diferentes de pontos. Todos os códigos serão organizados em uma única folha A4 para impressão.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    if (!hasGenerated) ...[
                      for (var i = 0; i < _pointsControllers.length; i++) ...[
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _pointsControllers[i],
                                keyboardType: TextInputType.number,
                                decoration: InputDecoration(
                                  labelText: 'Pontos do QR Code ${i + 1}',
                                  helperText: 'De 1 a 100.000 pontos',
                                  border: const OutlineInputBorder(),
                                  prefixIcon: const Icon(Icons.stars_rounded),
                                ),
                              ),
                            ),
                            if (_pointsControllers.length > 1) ...[
                              const SizedBox(width: 8),
                              IconButton(
                                tooltip: 'Remover',
                                onPressed: () => _removePointField(i),
                                icon: const Icon(Icons.remove_circle_outline),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (_pointsControllers.length < 4)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _addPointField,
                            icon: const Icon(Icons.add),
                            label: const Text('Adicionar outro QR Code'),
                          ),
                        ),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _creating ? null : _generateQrs,
                          icon: _creating
                              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.qr_code_2),
                          label: Text(_creating ? 'Gerando códigos...' : 'Gerar QR Codes'),
                        ),
                      ),
                    ] else ...[
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              Text('Prévia dos códigos', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                              const SizedBox(height: 12),
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: _qrCodes.length,
                                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 2,
                                  crossAxisSpacing: 12,
                                  mainAxisSpacing: 12,
                                  childAspectRatio: 0.82,
                                ),
                                itemBuilder: (context, index) {
                                  final qr = _qrCodes[index];
                                  return Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.center,
                                      children: [
                                        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                          Image.asset('assets/images/plim_logo.png', width: 22, height: 22),
                                          const SizedBox(width: 4),
                                          const Text('Plim', style: TextStyle(fontWeight: FontWeight.bold)),
                                        ]),
                                        const SizedBox(height: 4),
                                        Text(_companyName, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis),
                                        const SizedBox(height: 4),
                                        Flexible(child: QrImageView(data: 'plim-static-pay:${qr.code}', backgroundColor: Colors.white)),
                                        const SizedBox(height: 4),
                                        Chip(avatar: const Icon(Icons.stars_rounded, size: 16), label: Text('${qr.points} pontos')),
                                      ],
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _printing ? null : _printQrs,
                          icon: _printing ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.print_rounded),
                          label: Text(_printing ? 'Preparando impressão...' : 'Imprimir / Salvar em PDF'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => setState(() { _qrCodes = []; _error = null; }),
                        icon: const Icon(Icons.refresh),
                        label: const Text('Criar outros QR Codes'),
                      ),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Text(_error!, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                    const SizedBox(height: 14),
                    const Text('Cada código pode ser utilizado por clientes diferentes, sem limite de utilizações por código.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: Colors.grey)),
                  ],
                ),
              ),
            ),
    );
  }
}
