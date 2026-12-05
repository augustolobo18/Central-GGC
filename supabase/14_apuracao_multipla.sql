-- GGC Awards — 14: categoria de múltipla escolha no histórico (idempotente)
-- Anos de antes do site podem ter categoria em que cada eleitor marcou várias pessoas
-- (2025: "Fully Developed Brain"). Nelas a tela de resultados calcula a % de cada um sobre
-- quem votou (edicoes.votaram), não sobre o total de marcações. A urna do site continua com
-- um voto por categoria: encerrar_votacao() não preenche a coluna e ela fica false.

alter table public.apuracoes add column if not exists multipla boolean not null default false;
