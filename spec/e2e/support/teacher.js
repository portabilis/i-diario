// Sessão do professor do E2E, semeada pelo `rake e2e:seed`.
// Sem E2E_TEACHER_EMAIL o professor não existe na base, então o login dele não é tentado e os
// specs que dependem dessa sessão pulam com a mensagem abaixo.

const TEACHER_STATE = 'spec/e2e/.auth/teacher.json';
const TEACHER_EMAIL = process.env.E2E_TEACHER_EMAIL;
const TEACHER_SKIP_MESSAGE =
  'E2E_TEACHER_EMAIL não definida: o professor do E2E não foi semeado (rake e2e:seed)';

module.exports = { TEACHER_STATE, TEACHER_EMAIL, TEACHER_SKIP_MESSAGE };
