-- GGC Awards — 13: vencedor do GGC Of The Year visível nos resultados publicados (idempotente)
-- No empate, o vencedor escolhido pelo dev fica só em vencedores_ggc. Antes, só admin lia essa
-- tabela, então depois de publicar a tela de resultados dos votantes continuava mostrando
-- "Empate na liderança". Agora qualquer conta logada lê o vencedor dos anos já publicados
-- (mesma regra de edicoes/apuracoes). Ano encerrado e ainda não publicado continua só para admin.

drop policy if exists vencedores_ggc_select on public.vencedores_ggc;
create policy vencedores_ggc_select on public.vencedores_ggc for select to authenticated
  using (
    (select public.e_admin())
    or exists (select 1 from public.edicoes d where d.ano = vencedores_ggc.ano and d.publicada_em is not null)
  );
