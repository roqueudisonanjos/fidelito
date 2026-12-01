# Alterações — 02/12/2026

## Galeria de recompensas
- A consulta das recompensas da empresa agora inclui `media_urls`, além de `image_url`.
- O card já abre o visualizador em tela cheia com a lista completa de mídias, na ordem cadastrada; a capa é preservada e não é duplicada.
- O visualizador existente suporta imagens e vídeos.

## Expiração e limpeza de destaques
- O feed público já filtra destaques com `expires_at` vencido.
- Na abertura da tela Ofertas da empresa, o app exclui os registros vencidos e tenta remover do bucket `fidelito-images` todas as mídias associadas.
- A consulta da área da empresa retorna somente destaques ainda dentro do prazo, e a interface também oculta os que vencerem enquanto a tela estiver aberta.
- A exclusão manual de um destaque também remove suas mídias do Storage.

## Observação operacional
A limpeza física é acionada quando a empresa abre/atualiza a tela Ofertas; não foi configurado um agendador externo no Supabase. Mesmo antes dessa limpeza, os destaques vencidos não são exibidos aos clientes, pois a consulta pública filtra `expires_at`. Se a remoção de um objeto no Storage falhar por política/permissão ou indisponibilidade, o registro é removido e o arquivo poderá exigir limpeza posterior.
