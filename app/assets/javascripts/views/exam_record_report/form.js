$(document).ready(function () {
  'use strict';

  let flashMessages = new FlashMessages(),
    redirect_link_report_card = Routes.teacher_report_cards_pt_br_path(),
    redirect_link_conceptual_exams = Routes.conceptual_exams_pt_br_path(),
    redirect_link_descriptive_exams = Routes.new_descriptive_exam_pt_br_path(),
    message = `O <b>Registros de avaliações numéricas</b> apresentará somente as notas lançadas nos diários de avaliação e recuperações numéricas. Para conferência de notas conceituais e/ou descritivas acessar, respectivamente, o <a href="${redirect_link_report_card}"><b>Boletim do professor</b></a> ou as telas de <a href="${redirect_link_conceptual_exams}"><b>Diário de avaliações conceituais</b></a> e <a href="${redirect_link_descriptive_exams}"><b>Avaliações descritivas</b></a>.`;

  flashMessages.info(message);

  var $classroom = $('#exam_record_report_form_classroom_id'),
    $discipline = $('#exam_record_report_form_discipline_id'),
    $schoolStep = $('#exam_record_report_form_school_calendar_step_id'),
    $classroomStep = $('#exam_record_report_form_school_calendar_classroom_step_id'),
    $schoolStepContainer = $('[school-step-container]'),
    $classroomStepContainer = $('[classroom-step-container]'),
    $unity = $('#exam_record_report_form_unity_id');

  $unity.on('change', function () {
    clearFields();
    getClassrooms();
  });

  function clearFields() {
    $classroom.val('').select2({ data: [] });
    $discipline.val('').select2({ data: [] });
  }

  function getClassrooms() {
    const unity_id = $unity.select2('val');

    if (!_.isEmpty(unity_id)) {
      $.ajax({
        url: Routes.exam_record_report_classrooms_pt_br_path({
          unity_id: unity_id,
          format: 'json'
        }),
        success: handleFetchClassroomsSuccess,
        error: handleFetchClassroomsError
      });
    }
  }

  function handleFetchClassroomsSuccess(data) {
    $classroom.select2({ data: data.classrooms });
  }

  function handleFetchClassroomsError() {
    flashMessages.error('Ocorreu um erro ao buscar as turmas da escola selecionada.');
  }

  $classroom.on('change', function (e) {
    let classroom_id = $classroom.select2('val');

    $discipline.val('').select2({ data: [] });

    if (!_.isEmpty(classroom_id)) {
      // As duas buscas são independentes: a falha de uma não pode impedir a outra
      clearSteps();
      getStep();
      fetchDisciplines(classroom_id);
    } else {
      $discipline.val('').trigger('change');
      $schoolStep.select2({ data: [] }).trigger('change');
      $classroomStep.select2({ data: [] }).trigger('change');
    }
  });

  // A etapa da turma anterior não vale para a turma nova, então sai da tela na própria troca
  function clearSteps() {
    $schoolStep.val('').select2({ data: [] });
    $classroomStep.val('').select2({ data: [] });
  }

  function getStep() {
    let classroom_id = $classroom.select2('val');

    if (!_.isEmpty(classroom_id)) {
      return $.ajax({
        url: Routes.fetch_step_exam_record_report_pt_br_path({
          classroom_id: classroom_id,
          format: 'json'
        }),
        dataType: 'json',
        success: handleFetchStepByClassroomSuccess,
        error: handleFetchStepByClassroomError
      });
    }
  }

  // Turma com calendário próprio usa o campo de etapa da turma; as demais, o de etapa da escola
  function handleFetchStepByClassroomSuccess(data) {
    // Resposta sem a lista de etapas não diz qual campo preencher, então é tratada como falha da busca
    if (!data || !_.isArray(data.steps)) {
      if (window.console) { console.error('fetch_step: resposta sem a lista de etapas', data); }
      handleFetchStepByClassroomError();
      return;
    }

    const classroomSteps = data.step_type === 'classroom',
      steps = data.steps.map(function (step) {
        return { id: step['id'], text: step['description'] };
      }),
      $activeStep = classroomSteps ? $classroomStep : $schoolStep,
      $inactiveStep = classroomSteps ? $schoolStep : $classroomStep;

    $inactiveStep.val('').select2({ data: [] });
    $activeStep.val('').select2({ data: steps });
    $classroomStepContainer.toggleClass('hidden', !classroomSteps);
    $schoolStepContainer.toggleClass('hidden', classroomSteps);
  };

  function handleFetchStepByClassroomError() {
    flashMessages.error('Ocorreu um erro ao buscar a etapa da turma.');
  };

  function fetchDisciplines(classroom_id) {
    $.ajax({
      url: Routes.exam_record_report_disciplines_pt_br_path({ classroom_id: classroom_id, format: 'json' }),
      dataType: 'json',
      success: handleFetchDisciplinesSuccess,
      error: handleFetchDisciplinesError
    });
  };

  function handleFetchDisciplinesSuccess(data) {
    if (_.isEmpty(data.disciplines)) {
      flashMessages.error('Não existem disciplinas para a turma selecionada.');
      return;
    }

    $discipline.select2({ data: data.disciplines });

    // Com mais de uma disciplina, a escolha fica com o usuário
    if (data.disciplines.length === 1) {
      $discipline.val(data.disciplines[0].id).trigger('change');
    }
  };

  function handleFetchDisciplinesError() {
    flashMessages.error('Ocorreu um erro ao buscar as disciplinas da turma selecionada.');
  };

  $('form').submit(function (event) {
    var tempoEspera = 2000;

    // Define um timeout para habilitar o botão após o tempo de espera
    setTimeout(function () {
      $('#send-form').prop('disabled', false);
    }, tempoEspera);
  });
});
