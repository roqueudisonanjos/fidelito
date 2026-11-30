import 'package:flutter/material.dart';
import '../../widgets/company_rating_display.dart';
import 'package:go_router/go_router.dart';

import '../../services/company_offer_service.dart';
import '../../services/share_service.dart';
import '../../services/publication_view_service.dart';
import 'package:intl/intl.dart';
import '../../widgets/media_gallery_viewer.dart';

class SharedOfferDetailsPage extends StatefulWidget {
  const SharedOfferDetailsPage({super.key, required this.offerId});
  final String offerId;

  @override
  State<SharedOfferDetailsPage> createState() => _SharedOfferDetailsPageState();
}


class _SharedOfferDetailsPageState extends State<SharedOfferDetailsPage> {
  final _service = CompanyOfferService();
  final _publicationViewService = PublicationViewService();
  Map<String, dynamic>? _offer;
  bool _loading = true;
  String? _error;


  @override
  void initState() {
    super.initState();
    _load();
  }


  Future<void> _load() async {
    try {
      final offers = await _service.getPublicOffers();
      final matches = offers.where((item) => item['id']?.toString() == widget.offerId);
      if (!mounted) return;
      final found = matches.isEmpty ? null : matches.first;
      if (found != null) {
        await _publicationViewService.recordView(type: 'offer', id: widget.offerId);
      }
      if (!mounted) return;
      setState(() {
        _offer = found;
        _loading = false;
        if (_offer == null) _error = 'Esta oferta não está mais ativa ou disponível.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Não foi possível carregar os detalhes da oferta.';
        _loading = false;
      });
    }
  }



  String _money(dynamic cents) => NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(((cents as num?)?.toDouble() ?? 0) / 100);

  String _formatDate(dynamic value) {
    final date = DateTime.tryParse(value?.toString() ?? '')?.toLocal();
    if (date == null) return '—';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }


  @override
  Widget build(BuildContext context) {
    final offer = _offer;
    final company = offer == null ? <String, dynamic>{} : Map<String, dynamic>.from(offer['companies'] ?? {});
    final offerData = offer ?? <String, dynamic>{};
    final offerMedia = offerData['media_urls'] is List
        ? List<String>.from(offerData['media_urls'] as List)
        : <String>[if ((offerData['image_url']?.toString() ?? '').trim().isNotEmpty) offerData['image_url'].toString()];
    final companyName = company['name']?.toString() ?? 'Empresa';
    final priceCents = (offer?['price_cents'] as num?)?.toInt() ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalhes da oferta'),
        actions: [
          IconButton(
            tooltip: 'Ir para Home do Plim',
            icon: const Icon(Icons.home_outlined),
            onPressed: () => context.go('/home'),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if ((offerData['image_url']?.toString() ?? '').trim().isNotEmpty)
                      GestureDetector(
                        onTap: () {
                          showFullscreenMediaGallery(context, urls: offerMedia, description: offerData['description']?.toString());
                        },
                        child: Stack(children: [
                          ClipRRect(borderRadius: BorderRadius.circular(16), child: Image.network(offerData['image_url'].toString(), width: double.infinity, cacheWidth: 1000, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink())),
                          if (offerMedia.length > 1)
                            Positioned(right: 10, bottom: 10, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(20)), child: Row(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.collections, color: Colors.white, size: 16), const SizedBox(width: 5), Text('${offerMedia.length} mídias', style: const TextStyle(color: Colors.white, fontSize: 12))]))),
                        ]),
                      ),
                    const SizedBox(height: 16),
                    Text(offer?['title']?.toString() ?? 'Oferta', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    if ((offer?['description']?.toString() ?? '').trim().isNotEmpty)
                      Text(offer!['description'].toString(), style: Theme.of(context).textTheme.bodyLarge),
                    if (priceCents > 0) ...[
                      const SizedBox(height: 12),
                      Card(child: ListTile(
                        leading: const Icon(Icons.qr_code_2, color: Colors.green, size: 30),
                        title: Text(_money(priceCents), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20)),
                        subtitle: Text('${offer?['points_reward'] ?? 0} pontos concedidos no atendimento após o pagamento'),
                      )),
                    ],
                    const SizedBox(height: 12),
                    Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Validade da oferta', style: Theme.of(context).textTheme.titleSmall),
                      const SizedBox(height: 4),
                      Text('De ${_formatDate(offer?['starts_at'])} até ${_formatDate(offer?['ends_at'])}'),
                    ]))),
                    const SizedBox(height: 16),
                    Card(child: ListTile(
                      leading: Column(mainAxisSize: MainAxisSize.min, children: [
                        (company['logo_url']?.toString() ?? '').trim().isNotEmpty
                            ? CircleAvatar(backgroundImage: NetworkImage(company['logo_url'].toString()))
                            : const CircleAvatar(child: Icon(Icons.store_outlined)),
                        CompanyRatingLookup(companyId: company['id'].toString(), compact: true),
                      ]),
                      title: Text(companyName, style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text([company['city'], company['state']].where((v) => v != null && v.toString().trim().isNotEmpty).join(' - ')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/empresa/${company['id']}'),
                    )),
                    const SizedBox(height: 12),
                    SizedBox(width: double.infinity, child: OutlinedButton.icon(
                      icon: const Icon(Icons.store_outlined),
                      label: const Text('Ver empresa'),
                      onPressed: () => context.push('/empresa/${company['id']}'),
                    )),
                    SizedBox(width: double.infinity, child: FilledButton.icon(
                      icon: const Icon(Icons.share_outlined),
                      label: const Text('Compartilhar oferta'),
                      onPressed: () => ShareService.shareOffer(
                        companyName: companyName,
                        title: offer?['title']?.toString() ?? 'Oferta',
                        description: offer?['description']?.toString(),
                        companyLogoUrl: company['logo_url']?.toString(),
                        companyId: company['id']?.toString(),
                        offerId: offer?['id']?.toString(),
                      ),
                    )),
                  ]),
                ),
    );
  }
}
