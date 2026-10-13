# app/controllers/attendances_controller.rb
class AttendancesController < ApplicationController
  def index
    @attendances = Attendance.order(created_at: :desc).limit(10)
  end

  def check_in
    return err("Foto wajah tidak terdeteksi.") if params[:image].blank?

    result = FaceRecognitionService.extract_face(params[:image])
    return err(result[:error]) unless result[:success]

    emb = FaceRecognitionService.hex_to_float_array(result[:embedding])
    # user, score = HomomorphicMatchingService.search(emb, prefilter: true)
    # v2
    user, score = HomomorphicMatchingService.search(emb)
    if user && score >= FaceMatching::TAU
      user.attendances.create!(status: "Hadir",
        latitude: params[:latitude], longitude: params[:longitude])
      render json: { success: true, message: "Presensi berhasil! Halo, #{user.name}",
                     similarity_score: score.round(4) }
    else
      render json: { success: false, message: "Wajah tidak dikenali. Silakan coba lagi.",
                     highest_score_found: score.round(4) }, status: :unauthorized
    end
  end

  private
  def err(msg) = render(json: { success: false, message: msg }, status: :unprocessable_entity)
end