import 'package:flutter/material.dart';

import '../../widgets/company/company_bottom_navigation.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:geolocator/geolocator.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../../services/company_service.dart';
import '../../services/payment_service.dart';
import '../../core/config/business_categories.dart';
import '../../services/image_upload_service.dart';
import '../../widgets/change_password_section.dart';
import '../../widgets/delete_account_section.dart';

class CompanySetupPage extends StatefulWidget {
  const CompanySetupPage({super.key});

  @override
  State<CompanySetupPage> createState() => _CompanySetupPageState();
}

class _CompanySetupPageState extends State<CompanySetupPage> {
  final _formKey = GlobalKey<FormState>();

  final _nameController = TextEditingController();

  final _descriptionController = TextEditingController();

  final _phoneController = TextEditingController();

  final _addressController = TextEditingController();

  final _cityController = TextEditingController();
  final _stateController = TextEditingController();
  final _instagramController = TextEditingController();
  final _tiktokController = TextEditingController();
  double? _latitude;
  double? _longitude;
  bool _gettingLocation = false;

  final CompanyService _companyService = CompanyService();

  bool _loading = true;
  bool _uploadingLogo = false;
  String? _logoUrl;
  String? _businessCategory;
  final ImageUploadService _imageUploadService = ImageUploadService();

  bool _saving = false;

  bool _editing = false;

  String? _error;

  // ============================================================
  // INICIALIZAÇÃO
  // ============================================================

  @override
  void initState() {
    super.initState();

    _businessCategory = Supabase.instance.client.auth.currentUser?.userMetadata?['business_category']?.toString();
    _loadCompany();
  }

  // ============================================================
  // CARREGAR EMPRESA
  // ============================================================

  Future<void> _loadCompany() async {
    try {
      final company = await _companyService.getMyCompany();

      if (!mounted) return;

      if (company != null) {
        _nameController.text = company['name']?.toString() ?? '';

        _descriptionController.text = company['description']?.toString() ?? '';

        _phoneController.text = company['phone']?.toString() ?? '';

        _addressController.text = company['address']?.toString() ?? '';
        _cityController.text = company['city']?.toString() ?? '';
        _stateController.text = company['state']?.toString() ?? '';
        _instagramController.text = company['instagram_username']?.toString() ?? '';
        _tiktokController.text = company['tiktok_username']?.toString() ?? '';
        _businessCategory = company['category']?.toString() ?? _businessCategory;
        _logoUrl = company['logo_url']?.toString();
        _latitude = (company['latitude'] as num?)?.toDouble();
        _longitude = (company['longitude'] as num?)?.toDouble();

        setState(() {
          _editing = true;
          _loading = false;
        });
      } else {
        // Aproveita os dados informados na criação da conta para evitar
        // que o responsável precise digitar nome e WhatsApp novamente.
        // Os campos continuam editáveis caso os dados comerciais sejam diferentes.
        final user = Supabase.instance.client.auth.currentUser;
        final metadata = user?.userMetadata ?? <String, dynamic>{};
        Map<String, dynamic>? profile;

        if (user != null) {
          try {
            profile = await Supabase.instance.client
                .from('profiles')
                .select('full_name, whatsapp')
                .eq('id', user.id)
                .maybeSingle();
          } catch (error) {
            debugPrint(
              'Não foi possível carregar os dados do perfil para pré-preencher a empresa: $error',
            );
          }
        }

        if (!mounted) return;

        String firstNonEmpty(List<dynamic> values) {
          for (final value in values) {
            final text = value?.toString().trim() ?? '';
            if (text.isNotEmpty) return text;
          }
          return '';
        }

        _nameController.text = firstNonEmpty([
          profile?['full_name'],
          metadata['full_name'],
        ]);
        _phoneController.text = firstNonEmpty([
          profile?['whatsapp'],
          metadata['phone'],
        ]);

        setState(() {
          _editing = false;
          _loading = false;
        });
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        _loading = false;

        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  // ============================================================
  // SALVAR
  // ============================================================

  Future<void> _pickLogo() async {
    setState(() => _uploadingLogo = true);
    try {
      final url = await _imageUploadService.pickAndUpload(
        folder: 'companies',
        filePrefix: 'logo',
      );
      if (url != null && mounted) setState(() => _logoUrl = url);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingLogo = false);
    }
  }

  Future<void> _setCurrentLocation() async {
    setState(() => _gettingLocation = true);
    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw Exception('Ative a localização do dispositivo para abrir o mapa.');
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Permissão de localização não concedida.');
      }

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      if (!mounted) return;

      final initialPoint = LatLng(position.latitude, position.longitude);
      final selectedPoint = await showDialog<LatLng>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          var chosenPoint = initialPoint;
          return StatefulBuilder(
            builder: (context, setDialogState) {
              final size = MediaQuery.sizeOf(context);
              return AlertDialog(
                title: const Text('Localização do estabelecimento'),
                content: SizedBox(
                  width: size.width > 720 ? 640 : size.width * .82,
                  height: size.height * .58,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'O alfinete começa na localização atual do dispositivo. '
                        'Toque no mapa para movê-lo até o endereço do estabelecimento.',
                      ),
                      const SizedBox(height: 12),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: FlutterMap(
                            options: MapOptions(
                              initialCenter: initialPoint,
                              initialZoom: 16,
                              onTap: (tapPosition, point) {
                                setDialogState(() => chosenPoint = point);
                              },
                            ),
                            children: [
                              TileLayer(
                                urlTemplate:
                                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                userAgentPackageName: 'com.plim.app',
                              ),
                              MarkerLayer(
                                markers: [
                                  Marker(
                                    point: chosenPoint,
                                    width: 48,
                                    height: 56,
                                    child: const Icon(
                                      Icons.location_pin,
                                      color: Colors.red,
                                      size: 48,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'A localização só será salva quando você confirmar.',
                        style: TextStyle(fontSize: 12),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogContext).pop(),
                    child: const Text('Cancelar'),
                  ),
                  FilledButton.icon(
                    onPressed: () =>
                        Navigator.of(dialogContext).pop(chosenPoint),
                    icon: const Icon(Icons.check),
                    label: const Text('Confirmar localização'),
                  ),
                ],
              );
            },
          );
        },
      );

      if (!mounted || selectedPoint == null) return;
      setState(() {
        _latitude = selectedPoint.latitude;
        _longitude = selectedPoint.longitude;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Localização do estabelecimento selecionada.'),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
        );
      }
    } finally {
      if (mounted) setState(() => _gettingLocation = false);
    }
  }

  void _clearLocation() {
    setState(() {
      _latitude = null;
      _longitude = null;
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_businessCategory == null) {
      setState(() => _error = 'Selecione a categoria da empresa.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      if (_editing) {
        await _companyService.updateCompany(
          category: _businessCategory,
          name: _nameController.text.trim(),
          description: _descriptionController.text.trim().isEmpty
              ? null
              : _descriptionController.text.trim(),
          phone: _phoneController.text.trim().isEmpty
              ? null
              : _phoneController.text.trim(),
          address: _addressController.text.trim().isEmpty
              ? null
              : _addressController.text.trim(),
          city: _cityController.text.trim().isEmpty
              ? null
              : _cityController.text.trim(),
          state: _stateController.text.trim().isEmpty
              ? null
              : _stateController.text.trim(),
          logoUrl: _logoUrl,
          instagramUsername: _instagramController.text.trim(),
          tiktokUsername: _tiktokController.text.trim(),
          latitude: _latitude,
          longitude: _longitude,
        );

        if (!mounted) return;

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Dados da empresa atualizados com sucesso.'),
          ),
        );

        context.go('/company');
        return;
      }

      // Cria a empresa e libera o acesso automaticamente.
      await _companyService.createCompany(
        category: _businessCategory!,
        name: _nameController.text.trim(),
        description: _descriptionController.text.trim().isEmpty
            ? null
            : _descriptionController.text.trim(),
        phone: _phoneController.text.trim().isEmpty
            ? null
            : _phoneController.text.trim(),
        address: _addressController.text.trim().isEmpty
            ? null
            : _addressController.text.trim(),
        city: _cityController.text.trim().isEmpty
            ? null
            : _cityController.text.trim(),
        state: _stateController.text.trim().isEmpty
            ? null
            : _stateController.text.trim(),
      );
      // Salva logo e redes sociais opcionais no registro recém-criado,
      // somente se algum desses dados foi informado.
      if ((_logoUrl ?? '').trim().isNotEmpty ||
          _instagramController.text.trim().isNotEmpty ||
          _tiktokController.text.trim().isNotEmpty ||
          _latitude != null && _longitude != null) {
        await _companyService.updateCompany(
          category: _businessCategory,
          name: _nameController.text.trim(),
          description: _descriptionController.text.trim().isEmpty
          ? null
          : _descriptionController.text.trim(),
          phone: _phoneController.text.trim().isEmpty
          ? null
          : _phoneController.text.trim(),
          address: _addressController.text.trim().isEmpty
          ? null
          : _addressController.text.trim(),
          city: _cityController.text.trim(),
          state: _stateController.text.trim(),
          logoUrl: _logoUrl,
          instagramUsername: _instagramController.text.trim(),
          tiktokUsername: _tiktokController.text.trim(),
          latitude: _latitude,
          longitude: _longitude,
        );
      }

      // A empresa já é criada ativa; não há etapa de aprovação manual.

      if (!mounted) return;

      setState(() => _saving = false);

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('Sua empresa já está ativa!'),
            content: const Text(
              'O cadastro foi concluído e sua empresa já pode utilizar o Plim. '
              'Para começar a receber os pagamentos, configure agora sua conta bancária pela Stripe. '
              'Você também poderá fazer isso depois pela Home ou pela seção Gestão.',
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(dialogContext).pop();
                  if (mounted) context.go('/company');
                },
                child: const Text('Configurar depois'),
              ),
              FilledButton.icon(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  try {
                    final link = await PaymentService().createStripeOnboardingLink();
                    final uri = Uri.parse(link);
                    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
                      throw Exception('Não foi possível abrir a configuração da Stripe.');
                    }
                  } catch (error) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(error.toString().replaceFirst('Exception: ', ''))),
                      );
                    }
                  }
                  if (mounted) context.go('/company');
                },
                icon: const Icon(Icons.account_balance_outlined),
                label: const Text('Configurar conta bancária'),
              ),
            ],
          );
        },
      );
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _saving = false;
        _error = 'Não foi possível cadastrar a empresa: $error';
      });
    }
  }

  // ============================================================
  // DISPOSE
  // ============================================================

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    _stateController.dispose();
    _instagramController.dispose();
    _tiktokController.dispose();

    super.dispose();
  }

  // ============================================================
  // BUILD
  // ============================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Dados da empresa' : 'Configurar empresa'),
        actions: _editing
            ? [
                TextButton(
                  onPressed: _saving || _loading ? null : _save,
                  child: _saving
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Text('Salvar'),
                ),
              ]
            : null,
      ),
      bottomNavigationBar: _editing ? const CompanyBottomNavigation(selectedIndex: 2) : null,
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _buildForm(),
    );
  }

  // ============================================================
  // FORMULÁRIO
  // ============================================================

  Widget _buildForm() {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 20),

                Icon(
                  _editing ? Icons.business_outlined : Icons.business,
                  size: 70,
                ),

                const SizedBox(height: 20),

                Text(
                  _editing ? 'Dados da empresa' : 'Configure sua empresa',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  _editing
                      ? 'Atualize as informações da sua empresa.'
                      : 'Essas informações serão utilizadas no seu perfil dentro do Plim.',
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 32),

                Center(
                  child: Column(
                    children: [
                      CircleAvatar(
                        radius: 46,
                        backgroundImage: _logoUrl == null || _logoUrl!.isEmpty
                            ? null
                            : NetworkImage(_logoUrl!),
                        child: _logoUrl == null || _logoUrl!.isEmpty
                            ? const Icon(Icons.storefront, size: 42)
                            : null,
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _uploadingLogo ? null : _pickLogo,
                        icon: _uploadingLogo
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.image_outlined),
                        label: Text(
                          _uploadingLogo
                              ? 'Enviando imagem...'
                              : 'Escolher foto da empresa',
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),

                // ==================================================
                // CATEGORIA
                // ==================================================
                DropdownButtonFormField<String>(
                  initialValue: _businessCategory,
                  decoration: const InputDecoration(labelText: 'Categoria da empresa *'),
                  items: businessCategories.map((category) => DropdownMenuItem(value: category, child: Text(category))).toList(),
                  onChanged: _saving ? null : (value) => setState(() => _businessCategory = value),
                  validator: (value) => value == null ? 'Selecione uma categoria.' : null,
                ),
                const SizedBox(height: 16),

                // NOME
                // ==================================================
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Nome da empresa',
                    helperText:
                        'Preenchido com o nome do cadastro. Altere se o nome comercial for diferente.',
                    prefixIcon: Icon(Icons.business),
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Informe o nome da empresa.';
                    }

                    return null;
                  },
                ),

                const SizedBox(height: 16),

                // ==================================================
                // DESCRIÇÃO
                // ==================================================
                TextFormField(
                  controller: _descriptionController,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: 'Descrição',
                    hintText: 'Ex.: Serviços de estética variados',
                    alignLabelWithHint: true,
                    prefixIcon: Icon(Icons.description),
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 16),

                // ==================================================
                // WHATSAPP
                // ==================================================
                TextFormField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'WhatsApp comercial',
                    helperText:
                        'Preenchido com o WhatsApp do cadastro. Altere se a empresa usar outro número.',
                    prefixIcon: Icon(Icons.phone),
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final numbers = value?.replaceAll(RegExp(r'\D'), '') ?? '';

                    if (numbers.length < 10) {
                      return 'Informe um WhatsApp válido.';
                    }

                    return null;
                  },
                ),

                const SizedBox(height: 16),

                // ==================================================
                // ENDEREÇO
                // ==================================================
                TextFormField(
                  controller: _addressController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Endereço',
                    hintText: 'Ex.: Rua Goiás, Número 81, Getat',
                    alignLabelWithHint: true,
                    prefixIcon: Icon(Icons.location_on),
                    border: OutlineInputBorder(),
                  ),
                ),

                const SizedBox(height: 16),

                TextFormField(
                  controller: _cityController,
                  decoration: const InputDecoration(
                    labelText: 'Cidade',
                    hintText: 'Ex.: Tucuruí',
                    prefixIcon: Icon(Icons.location_city),
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Informe a cidade da empresa.'
                      : null,
                ),

                const SizedBox(height: 16),

                TextFormField(
                  controller: _stateController,
                  textCapitalization: TextCapitalization.characters,
                  maxLength: 2,
                  decoration: const InputDecoration(
                    labelText: 'UF',
                    hintText: 'Ex.: PA',
                    prefixIcon: Icon(Icons.map_outlined),
                    border: OutlineInputBorder(),
                    counterText: '',
                  ),
                ),

                const SizedBox(height: 16),

                // ==================================================
                // LOCALIZAÇÃO DO ESTABELECIMENTO (OPCIONAL)
                // ==================================================
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('Localização do estabelecimento (opcional)', style: TextStyle(fontWeight: FontWeight.w600)),
                        const SizedBox(height: 6),
                        Text(
                          _latitude != null && _longitude != null
                              ? 'Localização selecionada. Os clientes poderão abrir o mapa para encontrar o estabelecimento.'
                              : 'Abra o mapa, confira o alfinete e toque no endereço correto do estabelecimento. A localização atual do dispositivo é apenas o ponto inicial.',
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton.icon(
                              onPressed: _gettingLocation || _saving ? null : _setCurrentLocation,
                              icon: _gettingLocation
                                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                                  : const Icon(Icons.my_location),
                              label: Text(_gettingLocation ? 'Obtendo localização...' : _latitude == null ? 'Escolher no mapa' : 'Alterar no mapa'),
                            ),
                            if (_latitude != null && _longitude != null)
                              TextButton.icon(
                                onPressed: _saving ? null : _clearLocation,
                                icon: const Icon(Icons.delete_outline),
                                label: const Text('Remover'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // ==================================================
                // REDES SOCIAIS (OPCIONAIS)
                // ==================================================
                Text(
                  'Redes sociais (opcional)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _instagramController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'Instagram',
                    hintText: '@nomedaempresa',
                    prefixIcon: Icon(Icons.camera_alt_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _tiktokController,
                  keyboardType: TextInputType.url,
                  decoration: const InputDecoration(
                    labelText: 'TikTok',
                    hintText: '@nomedaempresa',
                    prefixIcon: Icon(Icons.music_note_outlined),
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 16),

                // ==================================================
                // ERRO
                // ==================================================
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),

                const ChangePasswordSection(),
                const SizedBox(height: 20),
                const DeleteAccountSection(isCompany: true),
                const SizedBox(height: 20),

                // ==================================================
                // BOTÃO DE CRIAÇÃO (na edição, salvar fica no topo)
                // ==================================================
                if (!_editing) SizedBox(
                  height: 52,
                  child: ElevatedButton(
                    onPressed: _saving ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(
                            _editing ? 'Salvar alterações' : 'Criar empresa',
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
