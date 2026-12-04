# Alterações — localização opcional do estabelecimento

- Adicionados os campos `latitude` e `longitude` à tabela `companies` por meio da migração `20261203000100_company_establishment_location.sql`.
- A tela de dados da empresa permite capturar a localização atual do dispositivo, atualizar ou remover as coordenadas. O preenchimento é opcional.
- A atualização cadastral persiste as coordenadas por meio da RPC `update_my_company`.
- A tela pública “Sobre a empresa” passa a exibir “Ver no mapa” quando existem coordenadas cadastradas, abrindo o Google Maps no local.
- Nenhuma localização é exibida no mapa quando a empresa não cadastrou coordenadas.

## Aplicação

Aplicar a nova migração no projeto Supabase antes de executar a versão atualizada do aplicativo.
