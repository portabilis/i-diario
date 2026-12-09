const { test, expect } = require('@playwright/test');

// Oráculo: o texto renderizado na tela (contador, mensagem do campo, mensagem do servidor e aviso)
// e a data exibida na lista depois do salvamento. O campo não tem `maxlength`: aceita o texto
// inteiro, digitado ou colado, e quem bloqueia o salvamento acima do limite é o servidor.

const MAX_LENGTH = 80;
const LIMIT_PHRASE = 'deve ter no máximo 80 caracteres';
const HINT = 'Máximo de 80 caracteres. Para textos longos, use o campo Observações.';
const TOO_LONG = 'deve ter no máximo 80 caracteres. Use o campo Observações para textos longos';
const OVER_LIMIT_WARNING =
  'A descrição desta avaliação tem mais de 80 caracteres. Recomendamos mover o texto para o campo Observações. O salvamento não é bloqueado enquanto a descrição não for alterada.';

const fieldOverMessage = (excess) =>
  `Descrição deve ter no máximo 80 caracteres. Você excedeu ${excess} ${
    excess === 1 ? 'caractere' : 'caracteres'
  }.`;

const longDescription = () => 'D'.repeat(MAX_LENGTH + 1);

// A tela pode ter outros avisos, como o de perfil incompleto: o de limite é achado pelo texto.
const overLimitWarning = (page) =>
  page.locator('.alert-warning', { hasText: 'tem mais de 80 caracteres' });

const descriptionField = (page) => page.locator('#avaliation_description');
const counter = (page, groupClass) => page.locator(`.${groupClass} .character-counter`);
const fieldMessage = (page, groupClass) =>
  page.locator(`.${groupClass} .character-counter-message`);
const multipleDescriptionField = (page) =>
  page.locator('#avaliation_multiple_creator_form_description');

const avaliationEditLinks = (page) =>
  page.locator('tbody tr').getByRole('link', { name: 'Editar' });

// A linha é localizada pelo link de edição, e não pelo texto: a coluna de descrição da lista mostra
// o nome do tipo de avaliação quando ele não permite desmembramento.
const avaliationRow = (page, editPath) =>
  page.locator('tbody tr').filter({ has: page.locator(`a[href="${editPath}"]`) });

// O campo de data tem inputmask (`data-mask="99/99/9999"`): `fill()` não altera o valor, então a
// troca é feita como o professor faz, com clique, seleção e digitação.
async function setDate(page, value) {
  const field = page.locator('#avaliation_test_date');

  await field.click();
  await field.press('ControlOrMeta+a');
  await field.pressSequentially(value);
}

async function submitSave(page) {
  await page.locator('input[type=submit][value="Salvar"]').click();
}

async function expectCounterOverLimit(page, groupClass, length) {
  await expect(counter(page, groupClass)).toHaveText(`${length}/${MAX_LENGTH}`);
  await expect(counter(page, groupClass)).toHaveClass(/character-counter-over/);
  await expect(fieldMessage(page, groupClass)).toHaveText(fieldOverMessage(length - MAX_LENGTH));
}

// A orientação sobre o limite tem de aparecer uma vez só depois de salvar: a contagem é sobre o
// texto visível da tela inteira, e não sobre um seletor, para pegar a mensagem repetida em qualquer
// lugar (topo do formulário ou embaixo do campo).
// A região `sr-only` do leitor de tela fica de fora: ela repete o texto de propósito e não é visível.
async function visibleLimitPhraseCount(page) {
  return page.evaluate((phrase) => {
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    let count = 0;
    let node;

    while ((node = walker.nextNode())) {
      const parent = node.parentElement;

      if (!parent || parent.closest('.sr-only')) continue;

      const style = window.getComputedStyle(parent);

      if (style.display === 'none' || style.visibility === 'hidden') continue;

      const text = node.textContent || '';
      let index = text.indexOf(phrase);

      while (index !== -1) {
        count += 1;
        index = text.indexOf(phrase, index + phrase.length);
      }
    }

    return count;
  }, LIMIT_PHRASE);
}

// A lista é a fonte do registro dos cenários de edição. A descrição é lida no próprio formulário,
// porque a coluna da lista nem sempre é a descrição. Devolve o caminho da primeira edição que atende
// ao critério, ou null quando a lista está vazia ou nenhuma atende.
async function openAvaliationEdit(page, matchesEditForm) {
  await page.goto('/avaliacoes');
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

  if ((await page.locator('td.no_record_found').count()) > 0) {
    return null;
  }

  const editPaths = await avaliationEditLinks(page).evaluateAll((links) =>
    links.map((link) => link.getAttribute('href'))
  );

  expect(
    editPaths.length,
    'a lista tem linhas, mas nenhum link Editar foi encontrado'
  ).toBeGreaterThan(0);

  for (const editPath of editPaths) {
    await page.goto(editPath);

    if (await matchesEditForm(page)) {
      return editPath;
    }
  }

  return null;
}

const descriptionLength = async (page) => (await descriptionField(page).inputValue()).length;

// Uma avaliação já gravada acima do limite exibe o aviso: o CT-04 e o CT-05 precisam de um registro
// dentro do limite, e o registro acima do limite tem os cenários próprios CT-07 e CT-08.
const withinLimit = async (page) => (await descriptionLength(page)) <= MAX_LENGTH;

// O tipo de avaliação que não permite desmembramento esconde a Descrição: o professor não a edita.
// A visibilidade só se decide depois das requisições que a tela dispara ao abrir.
async function overLimitAndEditable(page) {
  if ((await descriptionLength(page)) <= MAX_LENGTH) {
    return false;
  }

  await page.waitForLoadState('networkidle');

  return descriptionField(page).isVisible();
}

const NON_SCHOOL_DAY_ATTEMPTS = 5;

// Pula sábado e domingo, dias que o calendário da escola costuma não permitir lançamento. Feriado
// não é consultado: os cenários de troca de data tentam o dia útil seguinte quando o servidor recusa.
function nextWeekday(value) {
  const [day, month, year] = value.split('/').map(Number);
  const date = new Date(year, month - 1, day);

  do {
    date.setDate(date.getDate() + 1);
  } while (date.getDay() === 0 || date.getDay() === 6);

  const pad = (number) => String(number).padStart(2, '0');

  return `${pad(date.getDate())}/${pad(date.getMonth() + 1)}/${date.getFullYear()}`;
}

// O dia seguinte pode não ser letivo no calendário da escola: o servidor recusa com
// `deve ser um dia letivo` e a troca tenta a data seguinte, até o limite de tentativas.
// Devolve a última data tentada, que é a que a lista mostra quando o salvamento passa.
async function saveWithNextSchoolDay(page, originalDate) {
  let changedDate = originalDate;

  for (let attempt = 1; attempt <= NON_SCHOOL_DAY_ATTEMPTS; attempt += 1) {
    changedDate = nextWeekday(changedDate);
    await setDate(page, changedDate);
    await submitSave(page);
    await page.waitForLoadState('load');

    if (new URL(page.url()).pathname === '/avaliacoes') {
      return changedDate;
    }

    // Só a recusa por dia não letivo justifica tentar outra data.
    await expect(
      page.locator('.alert-danger', { hasText: 'deve ser um dia letivo' })
    ).toBeVisible();
  }

  return changedDate;
}

// O roteiro não deixa dado alterado na base: a data original volta depois do cenário, também quando
// ele falha ou estoura o tempo depois do primeiro salvamento.
async function restoreAvaliationDate(page, { editPath, originalDate }) {
  await page.goto(editPath);
  await setDate(page, originalDate);
  await submitSave(page);

  await expect(page).toHaveURL(/\/avaliacoes$/, { timeout: 15000 });
  await expect(avaliationRow(page, editPath)).toContainText(originalDate);
}

test.describe('Limite de 80 caracteres na Descrição da avaliação numérica', () => {
  test.describe('CT-01: cadastro novo mostra o texto de ajuda e o contador', () => {
    test('abre o formulário pelo menu com o contador em 0/80 e o texto de ajuda', async ({
      page,
    }) => {
      await page.goto('/avaliacoes');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      await page.getByRole('button', { name: 'Nova avaliação numérica' }).click();
      await page.getByRole('link', { name: 'Da turma' }).click();

      await expect(page).toHaveURL(/\/avaliacoes\/novo$/);
      await expect(descriptionField(page)).not.toHaveAttribute('maxlength');
      await expect(page.locator('.avaliation_description .help-block')).toHaveText(HINT);
      await expect(counter(page, 'avaliation_description')).toHaveText(`0/${MAX_LENGTH}`);
      await expect(fieldMessage(page, 'avaliation_description')).toBeHidden();
    });
  });

  test.describe('CT-02: o texto colado é aceito inteiro e o excesso é sinalizado no campo', () => {
    test('mantém a colagem completa, mostra quanto excede e limpa o erro ao voltar para 80', async ({
      page,
      context,
    }) => {
      await context.grantPermissions(['clipboard-read', 'clipboard-write']);
      await page.goto('/avaliacoes/novo');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      const pasted = 'P'.repeat(MAX_LENGTH + 12);

      await page.evaluate((text) => navigator.clipboard.writeText(text), pasted);
      await descriptionField(page).click();
      await descriptionField(page).press('ControlOrMeta+v');

      await expect(descriptionField(page)).toHaveValue(pasted);
      await expectCounterOverLimit(page, 'avaliation_description', MAX_LENGTH + 12);
      await expect(descriptionField(page)).toHaveAttribute('aria-invalid', 'true');

      for (let index = 0; index < 12; index += 1) {
        await descriptionField(page).press('Backspace');
      }

      await expect(counter(page, 'avaliation_description')).toHaveText(
        `${MAX_LENGTH}/${MAX_LENGTH}`
      );
      await expect(counter(page, 'avaliation_description')).not.toHaveClass(
        /character-counter-over/
      );
      await expect(fieldMessage(page, 'avaliation_description')).toBeHidden();
      await expect(descriptionField(page)).not.toHaveAttribute('aria-invalid');
    });
  });

  test.describe('CT-03: o backend recusa o cadastro novo acima de 80', () => {
    test('mostra a mensagem de limite e preserva a descrição digitada', async ({ page }) => {
      await page.goto('/avaliacoes/novo');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      await descriptionField(page).fill(longDescription());
      await expectCounterOverLimit(page, 'avaliation_description', MAX_LENGTH + 1);
      await submitSave(page);

      await expect(descriptionField(page)).toHaveValue(longDescription());
      await expectCounterOverLimit(page, 'avaliation_description', MAX_LENGTH + 1);

      // A orientação sobre o limite sai uma vez só, na mensagem do contador: o texto do servidor
      // não é repetido no topo nem abaixo do campo.
      await expect(page.locator('.alert-danger', { hasText: TOO_LONG })).toHaveCount(0);
      await expect(page.locator('.help-inline', { hasText: TOO_LONG })).toHaveCount(0);
      await expect(fieldMessage(page, 'avaliation_description')).toHaveCount(1);
      expect(await visibleLimitPhraseCount(page)).toBe(1);
    });
  });

  test.describe('CT-04: edição de avaliação existente salva alterando só a data', () => {
    let pendingDateRestore = null;

    // O roteiro não deixa dado alterado na base. A data original volta no afterEach, que o
    // Playwright roda com prazo próprio também quando o teste falha ou estoura o tempo depois do
    // primeiro salvamento.
    test.afterEach(async ({ page }) => {
      if (!pendingDateRestore) {
        return;
      }

      const { editPath, originalDate } = pendingDateRestore;

      pendingDateRestore = null;
      await restoreAvaliationDate(page, { editPath, originalDate });
    });

    test('salva a troca de data sem exigir mudança na descrição e restaura a data original', async ({
      page,
    }) => {
      // Com o app frio, a lista, a edição e o salvamento passam do tempo padrão do teste.
      test.slow();

      const editPath = await openAvaliationEdit(page, withinLimit);

      test.skip(
        !editPath,
        'sem avaliação com descrição dentro do limite para o usuário do .env.e2e'
      );

      const description = await descriptionField(page).inputValue();
      const originalDate = await page.locator('#avaliation_test_date').inputValue();

      await expect(overLimitWarning(page)).toHaveCount(0);
      await expect(counter(page, 'avaliation_description')).toHaveText(
        `${description.length}/${MAX_LENGTH}`
      );

      pendingDateRestore = { editPath, originalDate };

      const changedDate = await saveWithNextSchoolDay(page, originalDate);

      await expect(page).toHaveURL(/\/avaliacoes$/, { timeout: 15000 });
      await expect(avaliationRow(page, editPath)).toContainText(changedDate);
    });
  });

  test.describe('CT-05: edição com descrição acima de 80 é recusada sem o aviso de avaliação antiga', () => {
    let pendingDescriptionRestore = null;

    // Quando a recusa falha e a descrição longa chega a ser gravada, o afterEach devolve a descrição
    // anterior, para o roteiro não deixar dado alterado na base.
    test.afterEach(async ({ page }) => {
      if (!pendingDescriptionRestore) {
        return;
      }

      const { editPath, description } = pendingDescriptionRestore;

      pendingDescriptionRestore = null;
      await page.goto(editPath);

      if ((await descriptionField(page).inputValue()) === description) {
        return;
      }

      await descriptionField(page).fill(description);
      await submitSave(page);

      await expect(page).toHaveURL(/\/avaliacoes$/, { timeout: 15000 });
    });

    test('recusa a alteração, mantém a descrição gravada e não mostra o aviso de avaliação antiga', async ({
      page,
    }) => {
      const editPath = await openAvaliationEdit(page, withinLimit);

      test.skip(
        !editPath,
        'sem avaliação com descrição dentro do limite para o usuário do .env.e2e'
      );

      const description = await descriptionField(page).inputValue();

      pendingDescriptionRestore = { editPath, description };
      await descriptionField(page).fill(longDescription());
      await submitSave(page);

      await expect(descriptionField(page)).toHaveValue(longDescription());

      // A descrição re-renderizada foi alterada pelo professor, e o aviso amarelo mede a descrição
      // gravada: como a recusa não gravou o texto longo, o aviso não aparece. Quem orienta sobre o
      // limite é o contador do campo, em erro; o texto do servidor não é repetido.
      await expect(overLimitWarning(page)).toHaveCount(0);
      await expectCounterOverLimit(page, 'avaliation_description', MAX_LENGTH + 1);
      await expect(page.locator('.alert-danger', { hasText: TOO_LONG })).toHaveCount(0);
      await expect(page.locator('.help-inline', { hasText: TOO_LONG })).toHaveCount(0);
      await expect(fieldMessage(page, 'avaliation_description')).toHaveCount(1);
      expect(await visibleLimitPhraseCount(page)).toBe(1);

      // A alteração não foi gravada: a edição reaberta mostra a descrição anterior.
      await page.goto(editPath);

      await expect(descriptionField(page)).toHaveValue(description);
    });
  });

  test.describe('CT-06: cadastro em múltiplas turmas', () => {
    test('exibe contador e texto de ajuda, sinaliza e recusa a descrição acima de 80', async ({
      page,
    }) => {
      const groupClass = 'avaliation_multiple_creator_form_description';

      await page.goto('/avaliacoes/multiplas-turmas');
      await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });

      await expect(multipleDescriptionField(page)).not.toHaveAttribute('maxlength');
      await expect(page.locator(`.${groupClass} .help-block`)).toHaveText(HINT);
      await expect(counter(page, groupClass)).toHaveText(`0/${MAX_LENGTH}`);

      await multipleDescriptionField(page).fill(longDescription());
      await expectCounterOverLimit(page, groupClass, MAX_LENGTH + 1);
      await submitSave(page);

      await expect(page).toHaveURL(/\/avaliacoes\/criar-multiplas-turmas$/);
      await expect(multipleDescriptionField(page)).toHaveValue(longDescription());
      await expectCounterOverLimit(page, groupClass, MAX_LENGTH + 1);

      // O texto do servidor não é repetido no topo nem abaixo do campo; o contador é quem orienta.
      await expect(page.locator('.alert-danger', { hasText: TOO_LONG })).toHaveCount(0);
      await expect(page.locator('.help-inline', { hasText: TOO_LONG })).toHaveCount(0);
      await expect(fieldMessage(page, groupClass)).toHaveCount(1);
      expect(await visibleLimitPhraseCount(page)).toBe(1);
    });
  });

  test.describe('CT-07: avaliação já gravada acima de 80 abre com o contador neutro', () => {
    test('mostra o aviso e só sinaliza erro quando a descrição é alterada', async ({ page }) => {
      test.slow();

      const editPath = await openAvaliationEdit(page, overLimitAndEditable);

      test.skip(
        !editPath,
        'sem avaliação gravada acima do limite, com a Descrição visível, para o usuário do .env.e2e'
      );

      const description = await descriptionField(page).inputValue();

      await expect(overLimitWarning(page)).toHaveText(OVER_LIMIT_WARNING);
      await expect(counter(page, 'avaliation_description')).toHaveText(
        `${description.length}/${MAX_LENGTH}`
      );
      await expect(counter(page, 'avaliation_description')).not.toHaveClass(
        /character-counter-over/
      );
      await expect(fieldMessage(page, 'avaliation_description')).toBeHidden();

      // Só a tela muda: o cenário não salva.
      await descriptionField(page).press('End');
      await descriptionField(page).pressSequentially('X');

      await expectCounterOverLimit(page, 'avaliation_description', description.length + 1);
    });
  });

  test.describe('CT-08: avaliação já gravada acima de 80 salva a troca de data com o aviso visível', () => {
    let pendingDateRestore = null;

    // O roteiro não deixa dado alterado na base: a data original volta no afterEach, também quando
    // o teste falha ou estoura o tempo depois do primeiro salvamento.
    test.afterEach(async ({ page }) => {
      if (!pendingDateRestore) {
        return;
      }

      const { editPath, originalDate } = pendingDateRestore;

      pendingDateRestore = null;
      await restoreAvaliationDate(page, { editPath, originalDate });
    });

    test('salva a troca de data sem alterar a descrição longa e mantém o aviso de Observações', async ({
      page,
    }) => {
      test.slow();

      const editPath = await openAvaliationEdit(page, overLimitAndEditable);

      test.skip(
        !editPath,
        'sem avaliação gravada acima do limite, com a Descrição visível, para o usuário do .env.e2e'
      );

      const description = await descriptionField(page).inputValue();
      const originalDate = await page.locator('#avaliation_test_date').inputValue();

      await expect(overLimitWarning(page)).toHaveText(OVER_LIMIT_WARNING);
      await expect(counter(page, 'avaliation_description')).not.toHaveClass(
        /character-counter-over/
      );

      pendingDateRestore = { editPath, originalDate };

      const changedDate = await saveWithNextSchoolDay(page, originalDate);

      await expect(page).toHaveURL(/\/avaliacoes$/, { timeout: 15000 });
      await expect(avaliationRow(page, editPath)).toContainText(changedDate);

      // O limite só vale para a descrição alterada: a edição reaberta mantém o texto longo inteiro
      // e o aviso, sem que a troca de data tenha sido bloqueada.
      await page.goto(editPath);

      await expect(descriptionField(page)).toHaveValue(description);
      await expect(overLimitWarning(page)).toHaveText(OVER_LIMIT_WARNING);
    });
  });
});
