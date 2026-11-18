const { test, expect } = require('@playwright/test');

// Oráculo: a resposta que o navegador recebe do `Salvar` e a página que ela renderiza.
//
// O formulário manda o registro de conteúdo dentro do bloco
// `discipline_content_record[content_record_attributes]`, e a montagem do controller conta com ele:
// a criação atribui professor e conteúdos a um `content_record` que só existe se o bloco chegou, e a
// edição atualiza o registro existente pelos atributos aninhados. Requisição sem o bloco, ou com o
// bloco sem o `id` do registro atual, estoura antes da validação, e a tela devolve a página de erro
// (status 500, sem formulário e sem listagem). O conserto faz a criação voltar ao formulário com as
// validações e a edição gravar no registro que já existe.
//
// O formulário sempre manda os dois; quem produz a requisição incompleta é o cliente que a issue
// registra. Por isso os cenários tiram os campos do próprio formulário antes do clique e deixam o
// navegador enviar exatamente o que falta, em vez de reescrever o corpo por fora da tela.

const LISTAGEM = '/registros-de-conteudos-por-disciplina';
const NOVO = `${LISTAGEM}/novo`;
const CAMPOS_DO_REGISTRO_DE_CONTEUDO = '[name^="discipline_content_record[content_record_attributes]"]';
const CAMPO_ID = '#discipline_content_record_content_record_attributes_id';
const CAMPO_DATA = '#discipline_content_record_content_record_attributes_record_date';
const CAMPO_ATIVIDADES = '#discipline_content_record_content_record_attributes_daily_activities_record';
const CONTEUDOS_MARCADOS = '#contents-list input:checked';
const RESUMO = '#page_entries_info';
const TEXTO_ATIVIDADES = 'Atividade do registro sem os dados do conteúdo no teste de ponta a ponta';
const RENDER_TIMEOUT = 30000;

// O app roda em modo de desenvolvimento neste run: cada página recarrega o código da aplicação e as
// listagens passam dos 30 s do default do projeto.
test.describe.configure({ timeout: 120000 });

// O campo de data é exclusivo do formulário, que é o mesmo em novo e em editar.
async function abrirFormulario(page, caminho) {
  await page.goto(caminho);
  await expect(page.locator(CAMPO_DATA)).toBeVisible({ timeout: RENDER_TIMEOUT });
}

// A primeira linha da listagem é o registro que a tela oferece primeiro; o caminho da edição sai
// dela para o cenário não depender de um id fixo da base de demonstração.
async function caminhoDaPrimeiraEdicao(page) {
  await page.goto(LISTAGEM);

  const link = page.locator('table#resources tbody tr').first().locator('a[href$="/editar"]');

  await expect(link).toBeVisible({ timeout: RENDER_TIMEOUT });

  const caminho = await link.getAttribute('href');

  expect(caminho, `a listagem não trouxe o caminho de edição do primeiro registro: "${caminho}"`).toMatch(/\/editar$/);

  return caminho;
}

async function totalDaListagem(page) {
  await page.goto(LISTAGEM);
  await expect(page.locator(RESUMO)).toBeVisible({ timeout: RENDER_TIMEOUT });

  const resumo = (await page.locator(RESUMO).innerText()).replace(/\s+/g, ' ');
  const total = resumo.match(/de ([\d.,]+) no total/);

  expect(total, `total fora do formato esperado em "${resumo}"`).not.toBeNull();

  return Number(total[1].replace(/\D/g, ''));
}

async function conteudosMarcados(page) {
  return page.locator(CONTEUDOS_MARCADOS).evaluateAll((campos) => campos.map((campo) => campo.value));
}

async function removerCampos(page, seletor) {
  const removidos = await page.evaluate((alvo) => {
    const campos = Array.from(document.querySelectorAll(alvo));

    campos.forEach((campo) => campo.remove());

    return campos.length;
  }, seletor);

  expect(removidos, `o formulário não tinha nenhum campo para "${seletor}"`).toBeGreaterThan(0);
}

// O `Salvar` dispara o POST pelo próprio navegador, e a resposta é o que a tela mostra depois dele.
async function salvar(page) {
  const resposta = page.waitForResponse(
    (pedido) => pedido.request().method() === 'POST' && pedido.url().includes(LISTAGEM)
  );

  await page.getByRole('button', { name: 'Salvar' }).click();

  const status = (await resposta).status();

  await page.waitForLoadState('load');

  return status;
}

test.describe('Diário de conteúdo por componente: salvamento com requisição incompleta', () => {
  test.describe('CT-01: criar o registro sem os dados do registro de conteúdo', () => {
    test('volta ao formulário com as validações, sem gravar registro', async ({ page }) => {
      const totalAntes = await totalDaListagem(page);

      await abrirFormulario(page, NOVO);
      await removerCampos(page, CAMPOS_DO_REGISTRO_DE_CONTEUDO);

      const status = await salvar(page);

      expect(status, 'o salvamento sem os dados do registro de conteúdo não devolveu o formulário').toBe(200);

      await expect(page).toHaveURL(new RegExp(`${LISTAGEM}$`));
      await expect(page.locator(CAMPO_DATA)).toBeVisible({ timeout: RENDER_TIMEOUT });
      await expect(page.getByText('Por favor, verifique os campos obrigatórios')).toBeVisible();
      await expect(page.getByText('Ao menos um conteúdo deve ser selecionado')).toBeVisible();
      await expect(page.locator('.help-inline').filter({ hasText: 'não pode ficar em branco' }).first()).toBeVisible();

      expect(await totalDaListagem(page), 'o salvamento incompleto gravou um registro').toBe(totalAntes);
    });
  });

  test.describe('CT-02: editar o registro sem o id do registro de conteúdo', () => {
    test('grava no registro de conteúdo existente e mantém os conteúdos escolhidos', async ({ page }) => {
      const caminho = await caminhoDaPrimeiraEdicao(page);

      await abrirFormulario(page, caminho);

      const idAntes = await page.locator(CAMPO_ID).inputValue();
      const atividadesAntes = await page.locator(CAMPO_ATIVIDADES).inputValue();
      const conteudosAntes = await conteudosMarcados(page);

      expect(idAntes, 'o formulário de edição abriu sem o id do registro de conteúdo').not.toBe('');

      await page.locator(CAMPO_ATIVIDADES).fill(TEXTO_ATIVIDADES);
      await removerCampos(page, `[name="discipline_content_record[content_record_attributes][id]"]`);

      const status = await salvar(page);

      // a edição responde com o redirecionamento para a listagem; a requisição incompleta estoura antes
      expect(status, 'o salvamento sem o id do registro de conteúdo não voltou para a listagem').toBe(302);
      await expect(page).toHaveURL(new RegExp(`${LISTAGEM}$`));

      await abrirFormulario(page, caminho);

      expect(
        await page.locator(CAMPO_ID).inputValue(),
        'o salvamento trocou o registro de conteúdo do lançamento'
      ).toBe(idAntes);
      await expect(page.locator(CAMPO_ATIVIDADES)).toHaveValue(TEXTO_ATIVIDADES);
      expect(await conteudosMarcados(page), 'o salvamento perdeu os conteúdos marcados').toEqual(conteudosAntes);

      // o texto das atividades voltou vazio no registro da base do run: devolve o que encontrou
      await page.locator(CAMPO_ATIVIDADES).fill(atividadesAntes);

      expect(await salvar(page), 'a devolução do texto das atividades não voltou para a listagem').toBe(302);

      await abrirFormulario(page, caminho);
      await expect(page.locator(CAMPO_ATIVIDADES)).toHaveValue(atividadesAntes);
    });
  });

  test.describe('CT-03: editar o registro sem os dados do registro de conteúdo', () => {
    test('mantém o registro de conteúdo e os conteúdos, e volta para a listagem', async ({ page }) => {
      const caminho = await caminhoDaPrimeiraEdicao(page);

      await abrirFormulario(page, caminho);

      const idAntes = await page.locator(CAMPO_ID).inputValue();
      const conteudosAntes = await conteudosMarcados(page);

      expect(conteudosAntes, 'o formulário de edição abriu sem nenhum conteúdo marcado').not.toHaveLength(0);

      await removerCampos(page, CAMPOS_DO_REGISTRO_DE_CONTEUDO);

      const status = await salvar(page);

      expect(status, 'o salvamento sem os dados do registro de conteúdo não voltou para a listagem').toBe(302);
      await expect(page).toHaveURL(new RegExp(`${LISTAGEM}$`));

      await abrirFormulario(page, caminho);

      expect(
        await page.locator(CAMPO_ID).inputValue(),
        'o salvamento trocou o registro de conteúdo do lançamento'
      ).toBe(idAntes);
      expect(await conteudosMarcados(page), 'o salvamento zerou os conteúdos do registro').toEqual(conteudosAntes);
    });
  });
});
