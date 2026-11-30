class AddShowTotalAbsencesOnAttendanceRecordReportToGeneralConfigurations < ActiveRecord::Migration[5.0]
  def change
    add_column :general_configurations, :show_total_absences_on_attendance_record_report, :boolean, default: false
  end
end
