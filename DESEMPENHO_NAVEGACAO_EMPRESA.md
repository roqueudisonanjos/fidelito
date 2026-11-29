# Melhorias de desempenho — navegação da empresa

## O que foi identificado

A rota `/company/rewards` reutiliza `CompanyHomePage(showOnlyPromotions: true)`. Não é uma tela de fidelidade aninhada dentro da Home na árvore visual, mas a mesma classe StatefulWidget atendia as duas rotas.

O problema era que `initState()` chamava `_loadData()` e, antes de verificar `showOnlyPromotions`, a implementação carregava dashboard, empresa, avaliações, recompensas e solicitações pendentes de QR. A tela de fidelidade precisava apenas dos dados básicos da empresa e das recompensas. Isso fazia várias consultas desnecessárias atrasarem sua abertura.

## Ajustes feitos

- A carga da tela de fidelidade agora segue um caminho próprio e leve: busca dados básicos da empresa e, em seguida, suas recompensas. Não carrega dashboard, estatísticas, avaliações nem solicitações QR.
- A Home deixou de carregar a lista completa de recompensas, que só é necessária na tela de fidelidade.
- A Home reutiliza o ID e os dados da empresa já retornados por `CompanyDashboardService`, eliminando uma consulta repetida à tabela `companies`.
- As consultas independentes de avaliações e solicitações QR são executadas em paralelo.
- No serviço do dashboard, consultas de transações e QR Codes são executadas em paralelo e selecionam apenas as colunas usadas nos cálculos.
- Na tela Divulgação, dados da empresa, ofertas, destaques e contagens de visualizações são carregados em paralelo após obter o ID da empresa.

## Observações

- A navegação continua usando as rotas existentes; não foi feita uma migração arriscada para uma navegação persistente por abas.
- O dashboard ainda precisa ler os IDs de clientes das transações para calcular clientes únicos. Em empresas com histórico muito grande, uma RPC agregada no Supabase e índices adequados podem trazer ganhos adicionais, mas exigem validar o esquema e as regras atuais do banco.
- O ambiente desta edição não possui Flutter/Dart instalado. O código foi revisado e o ZIP foi testado quanto à integridade, mas `flutter analyze` e testes de execução precisam ser feitos localmente.
