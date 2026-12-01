$(function () {
  'use strict';

  let flashMessages = new FlashMessages();
  let examRule = null;
  let $unity = $('#school_term_recovery_diary_record_recovery_diary_record_attributes_unity_id');
  let $classroom = $('#school_term_recovery_diary_record_recovery_diary_record_attributes_classroom_id');
  let $discipline = $('#school_term_recovery_diary_record_recovery_diary_record_attributes_discipline_id');
  let $step = $('#school_term_recovery_diary_record_step_id');
  let $recorded_at = $('#school_term_recovery_diary_record_recorded_at');
  let $submitButton = $('input[type=submit]');

  $classroom.on('change', async function () {
    var classroom_id = $classroom.select2('val');

    if (!_.isEmpty(classroom_id)) {
      await getStep(classroom_id);
      await getNumberOfDecimalPlaces(classroom_id);
      await fetchDisciplines(classroom_id);

      $recorded_at.val(null).trigger('change');
    } else {
      $discipline.select2({ data: [] }).trigger('change');
      $step.select2({ data: [] }).trigger('change');
    }
  });

  $discipline.on('change', async function () {
    $recorded_at.val(null).trigger('change');
  });


  async function getStep(classroom_id) {
    return $.ajax({
      url: Routes.fetch_step_school_term_recovery_diary_records_pt_br_path({
        classroom_id: classroom_id,
        format: 'json'
      }),
      success: handleFetchStepByClassroomSuccess,
      error: handleFetchStepByClassroomError
    });
  }

  function handleFetchStepByClassroomSuccess(data) {
    let selectedSteps = data.map(function (step) {
      return { id: step['id'], text: step['description'] };
    });

    $step.select2({ data: selectedSteps });
  };

  function handleFetchStepByClassroomError() {
    flashMessages.error('Ocorreu um erro ao buscar a etapa da turma.');
  };

  async function getNumberOfDecimalPlaces(classroom_id) {
    return $.ajax({
      url: Routes.fetch_number_of_decimal_places_school_term_recovery_diary_records_pt_br_path({
        classroom_id: classroom_id,
        format: 'json'
      }),
      success: handleFetchNumberOfDecimalByClassroomSuccess,
      error: handleFetchNumberOfDecimalByClassroomError
    });
  }

  function handleFetchNumberOfDecimalByClassroomSuccess() {
  };

  function handleFetchNumberOfDecimalByClassroomError() {
    flashMessages.error('É necessário configurar uma avaliação numérica');
  };

  async function fetchDisciplines(classroom_id) {
    $.ajax({
      url: Routes.disciplines_pt_br_path({ classroom_id: classroom_id, without_grouper: true, format: 'json' }),
      success: handleFetchDisciplinesSuccess,
      error: handleFetchDisciplinesError
    });
  };

  function handleFetchDisciplinesSuccess(disciplines) {
    var selectedDisciplines = disciplines.map(function (discipline) {
      return { id: discipline['id'], text: discipline['description'] };
    });

    $discipline.select2({ data: selectedDisciplines });

    // Define a primeira opção como selecionada por padrão
    $discipline.val(selectedDisciplines[0].id).trigger('change');
  };

  function handleFetchDisciplinesError() {
    flashMessages.error('Ocorreu um erro ao buscar as disciplinas da turma selecionada.');
  };


  function fetchExamRule() {
    let classroom_id = $classroom.select2('val');

    if (!_.isEmpty(classroom_id)) {
      $.ajax({
        url: Routes.for_school_term_type_recovery_exam_rules_pt_br_path({ classroom_id: classroom_id, format: 'json' }),
        success: handleFetchExamRuleSuccess,
        error: handleFetchExamRuleError
      });
    }
  }

  function handleFetchExamRuleSuccess(data) {
    if (!$.isEmptyObject(data)) {
      examRule = data.exam_rule;

      if (!$.isEmptyObject(examRule) && examRule.recovery_type === 0) {
        flashMessages.error('A turma selecionada está configurada para não permitir o lançamento de recuperações de etapas.');
      } else {
        flashMessages.pop('');
      }
    }
  }

  function handleFetchExamRuleError() {
    flashMessages.error('Ocorreu um erro ao buscar a regra de avaliação da turma selecionada.');
  }

  $recorded_at.on('focusin', function () {
    $(this).data('oldDate', $(this).val());
  });

  function checkPersistedDailyNote() {
    let step_id = $step.select2('val');
    let classroom_id = $classroom.select2('val');

    let filter = {
      by_classroom_id: $classroom.select2('val'),
      by_unity_id: $unity.select2('val'),
      by_discipline_id: $discipline.select2('val'),
      by_step_id: step_id,
      with_daily_note_students: true
    };

    if (!_.isEmpty(step_id) && !_.isEmpty(classroom_id)) {
      $.ajax({
        url: Routes.search_daily_notes_pt_br_path({ filter: filter, format: 'json' }),
        success: handleFetchCheckPersistedDailyNoteSuccess,
        error: handleFetchCheckPersistedDailyNoteError
      });
    }
  }

  function handleFetchCheckPersistedDailyNoteSuccess(data) {
    if (_.isEmpty(data.daily_notes)) {
      flashMessages.error('A turma selecionada não possui notas lançadas nesta etapa.');
    } else {
      flashMessages.pop('');
      let step_id = $step.select2('val');
      let recorded_at = $recorded_at.val();
      fetchStudentsInRecovery($classroom.select2('val'), $discipline.select2('val'), examRule, step_id, recorded_at, studentInStepRecovery);
    }
  }

  function studentInStepRecovery(data) {
    let students = data.students;

    if (!_.isEmpty(students)) {
      let element_counter = 0;
      let existing_ids = [];
      let fetched_ids = [];

      hideNoItemMessage();

      $('#recovery-diary-record-students').children('tr').each(function () {
        if (!$(this).hasClass('destroy')) {
          existing_ids.push(parseInt(this.id));
        }
      });
      existing_ids.shift();

      if (_.isEmpty(existing_ids)) {
        _.each(students, function (student) {
          let element_id = new Date().getTime() + element_counter++;

          buildStudentField(element_id, student);
        });
        loadDecimalMasks();
      } else {
        $.each(students, function (index, student) {
          let fetched_id = student.id;

          fetched_ids.push(fetched_id);

          if ($.inArray(fetched_id, existing_ids) == -1) {
            if ($('#' + fetched_id).length != 0 && $('#' + fetched_id).hasClass('destroy')) {
              restoreStudent(fetched_id);
            } else {
              let element_id = new Date().getTime() + element_counter++;

              buildStudentField(element_id, student, index);
            }
            existing_ids.push(fetched_id);
          }
        });

        loadDecimalMasks();

        _.each(existing_ids, function (existing_id) {
          if ($.inArray(existing_id, fetched_ids) == -1) {
            removeStudent(existing_id);
          }
        });
      }

      updateStatusLegend();
    } else {
      $recorded_at.val($recorded_at.data('oldDate'));

      flashMessages.error('Nenhum aluno encontrado.');
    }

    function buildStudentField(element_id, student, index = null) {
      let status_badge = '';

      if (student.in_active_search) {
        status_badge = renderStudentStatusBadge('active-search');
      } else if (!student.active) {
        status_badge = renderStudentStatusBadge('inactive');
      } else if (student.dependence) {
        status_badge = renderStudentStatusBadge('dependence');
      } else if (student.exempted_from_discipline) {
        status_badge = renderStudentStatusBadge('exempted-from-discipline');
      }

      let html = JST['templates/school_term_recovery_diary_records/student_fields']({
        id: student.id,
        name: student.name,
        average: student.average,
        scale: 2,
        element_id: element_id,
        status_badge: status_badge,
        active: student.active,
        exempted_from_discipline: student.exempted_from_discipline,
        in_active_search: student.in_active_search
      });

      let $tbody = $('#recovery-diary-record-students');

      if ($.isNumeric(index)) {
        $(html).insertAfter($tbody.children('tr')[index]);
      } else {
        $tbody.append(html);
      }
    }

    function removeStudent(id) {
      $('#' + id).hide();
      $('#' + id).addClass('destroy');
      $('.nested-fields#' + id + ' [id$=_destroy]').val(true);
    }

    function restoreStudent(id) {
      $('#' + id).show();
      $('#' + id).removeClass('destroy');
      $('.nested-fields#' + id + ' [id$=_destroy]').val(false);
    }
  }

  function handleFetchCheckPersistedDailyNoteError() {
    flashMessages.error('Ocorreu um erro ao buscar as notas lançadas para esta turma nesta etapa.');
  }

  function hideNoItemMessage() {
    $('.no_item_found').hide();
  }

  function showNoItemMessage() {
    if (!$('.nested-fields').is(":visible")) {
      $('.no_item_found').show();
    }
  }

  function loadDecimalMasks() {
    let numberOfDecimalPlaces = $('#recovery-diary-record-students').data('scale');
    $('.nested-fields input.decimal').inputmask('customDecimal', { digits: numberOfDecimalPlaces });
  }

  function updateStatusLegend() {
    var statuses = ['inactive', 'dependence', 'exempted-from-discipline', 'active-search'];
    var anyVisible = false;

    statuses.forEach(function (status) {
      var hasBadge = $('#recovery-diary-record-students .badge-status--' + status).length > 0;
      $('.student-status-legend__item[data-status="' + status + '"]').toggle(hasBadge);
      if (hasBadge) { anyVisible = true; }
    });

    $('.student-status-legend').toggle(anyVisible);
  }

  $step.on('change', function () {
    checkPersistedDailyNote();
  });

  $recorded_at.on('change', function () {
    checkPersistedDailyNote();
  });

  $submitButton.on('click', function () {
    $recorded_at.unbind();
  });

  $(document).on('keydown', '.nested-fields input.decimal', function(e) {
    if (e.keyCode === 13) {
      e.preventDefault();
      var inputs = $('.nested-fields input.decimal:not([readonly])');
      var currentIndex = inputs.index(this);

      if (currentIndex < inputs.length - 1) {
        inputs.eq(currentIndex + 1).focus();
      }
    }
  });

  fetchExamRule();
  loadDecimalMasks();
  updateStatusLegend();
});
