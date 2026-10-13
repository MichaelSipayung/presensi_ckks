class AttendancesController < ApplicationController
  def index
    @attendances = Attendance.order(created_at: :desc).limit(10)
  end

  def create
    unless params[:image].present?
      return render json: { success: false, message: "Foto wajah tidak terdeteksi dari kamera." },
                     status: :unprocessable_entity
    end

    # ---- TAHAP BARU: analisis kualitas gambar -> parameter fuzzy ----
    quality = ImageQualityAnalyzer.analyze(params[:image])
    fuzzy = FuzzyThresholdEngine.calculate(quality[:brightness], quality[:sharpness])

    result = FaceRecognitionService.extract_face(params[:image])
    unless result[:success]
      return render json: { success: false, message: result[:error] }, status: :unprocessable_entity
    end

    camera_vector = VectorRotationCipher.l2_normalize(
      FaceRecognitionService.hex_to_float_array(result[:embedding])
    )
    global_vector = VectorRotationCipher.apply_global_rotation(camera_vector)
    hash, probe_hashes = VectorRotationCipher.tier1_hash_and_probes(global_vector)

    # ---- Pakai k_limit & threshold DINAMIS dari fuzzy engine, bukan nilai tetap ----
    t_start = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    candidates = User.where(tier1_hash: probe_hashes)
    best_user, best_similarity = VectorRotationCipher.find_best_match(candidates, global_vector)

    used_fallback = best_user.nil? || (1.0 - best_similarity) > (1.0 - fuzzy[:threshold])
    if used_fallback
      heuristic_candidates = VectorRotationCipher.adaptive_neighbor_search(hash, limit: fuzzy[:k_limit])
      best_user, best_similarity = VectorRotationCipher.find_best_match(heuristic_candidates, global_vector)
    end
    total_time_ms = (Process.clock_gettime(Process::CLOCK_MONOTONIC) - t_start) * 1000.0

    match_found = best_user.present? && best_similarity >= fuzzy[:threshold]

    PerformanceLog.create!(
      event_type: "attendance_fuzzy",
      tier1_hash: hash,
      used_fallback: used_fallback,
      total_time_ms: total_time_ms.round(4),
      best_similarity: best_similarity.round(6),
      match_found: match_found,
      matched_user_id: best_user&.id,
      brightness_score: quality[:brightness],
      sharpness_score: quality[:sharpness],
      fuzzy_k_limit: fuzzy[:k_limit],
      fuzzy_threshold: fuzzy[:threshold],
      fuzzy_status: fuzzy[:status]
    )

    if match_found
      best_user.attendances.create!(status: "Hadir", latitude: params[:latitude], longitude: params[:longitude])
      render json: {
        success: true, message: "Presensi berhasil! Halo, #{best_user.name}",
        similarity_score: best_similarity.round(4), quality_info: quality, fuzzy_params: fuzzy
      }
    else
      render json: {
        success: false, message: "Wajah tidak dikenali. Silakan coba lagi.",
        highest_score_found: best_similarity.round(4), quality_info: quality, fuzzy_params: fuzzy
      }, status: :unauthorized
    end
  end
end