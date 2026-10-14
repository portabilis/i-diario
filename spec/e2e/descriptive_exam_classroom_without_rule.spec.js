const { test, expect } = require('@playwright/test');

// Oráculo: a resposta que o navegador entrega. A turma do perfil do usuário do `.env.e2e` tem regra
// de avaliação que não permite avaliação descritiva, então o cadastro responde com o alerta e volta
// para a página inicial. Sem a correção, a action seguia depois do redirect: o `create` renderizava
// o formulário de novo e a resposta saía como `AbstractController::DoubleRenderError` (erro 500).
const NEW_PATH = '/avaliacoes-descritivas/novo';
const RULE_ALERT =
  'A regra de avaliação da turma informada não permite lançamento de avaliações descritivas.';
const OPINION_TYPE_BY_STEP = '3';

const ruleAlert = (page) => page.locator('#flash-messages .alert-danger', { hasText: RULE_ALERT });

async function openHome(page) {
  await page.goto('/');
  await expect(page.locator('#left-panel')).toBeVisible({ timeout: 15000 });
}

// A turma do perfil vem no seletor de perfil do layout. É ela que decide a regra de avaliação da
// action, e não a turma enviada no formulário (`DescriptiveExamsController#select_options_by_user`).
async function currentClassroomId(page) {
  const field = page.locator('input[name="user[current_classroom_id]"]');

  await expect(field).toHaveValue(/\d+/);

  return field.inputValue();
}

// O formulário de cadastro não é montado para a turma sem regra descritiva: o `new` redireciona
// antes. O envio abaixo reproduz o POST do formulário, com os mesmos campos que o cadastro usa - a
// etapa em branco é o que faz o registro não passar na validação e cair no ramo que re-renderizaria
// o formulário. Nada é gravado.
async function submitCreateForm(page, classroomId) {
  const token = await page.locator('meta[name="csrf-token"]').getAttribute('content');

  await page.evaluate(
    ({ token, classroomId, opinionType }) => {
      const form = document.createElement('form');

      form.id = 'e2e-descriptive-exam-form';
      form.method = 'post';
      form.action = '/avaliacoes-descritivas';

      const fields = {
        authenticity_token: token,
        'descriptive_exam[classroom_id]': classroomId,
        'descriptive_exam[opinion_type]': opinionType,
        'descriptive_exam[step_id]': ''
      };

      Object.entries(fields).forEach(([name, value]) => {
        const input = document.createElement('input');

        input.type = 'hidden';
        input.name = name;
        input.value = value;
        form.appendChild(input);
      });

      document.body.appendChild(form);
    },
    { token, classroomId, opinionType: OPINION_TYPE_BY_STEP }
  );

  // O clique não serve aqui: o painel lateral do app cobre o formulário injetado. A espera pela
  // resposta do POST evita a corrida com a navegação que o envio dispara.
  const submitted = page.waitForResponse((response) => {
    return response.request().method() === 'POST' && response.url().includes('/avaliacoes-descritivas');
  });

  await page.evaluate(() => document.getElementById('e2e-descriptive-exam-form').submit());

  return submitted;
}

test.describe('Avaliação descritiva em turma sem regra que permita descritiva', () => {
  test.describe('CT-01: o cadastro novo volta para a página inicial com o alerta da regra', () => {
    test('não abre o formulário e informa que a regra não permite o lançamento', async ({ page }) => {
      await openHome(page);

      await page.goto(NEW_PATH);

      await expect(page).toHaveURL(/\/$/);
      await expect(ruleAlert(page)).toBeVisible();
      await expect(page.locator('input#descriptive_exam_classroom_id')).toHaveCount(0);
    });
  });

  test.describe('CT-02: o envio do formulário não renderiza a tela depois do redirect', () => {
    test('volta para a página inicial com o alerta da regra', async ({ page }) => {
      await openHome(page);

      const classroomId = await currentClassroomId(page);
      const response = await submitCreateForm(page, classroomId);

      expect(response.status()).toBe(302);
      await expect(ruleAlert(page)).toBeVisible();
    });
  });
});
