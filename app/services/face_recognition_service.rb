# frozen_string_literal: true
require "open3"
require "base64"
require "securerandom"

# FaceRecognitionService (versi ramping untuk aplikasi HE/CKKS)
# ------------------------------------------------------------
# Hanya dua tanggung jawab:
#   * extract_face : foto base64 -> embedding SFace 128-d (hex) via mesin C++
#   * hex_to_float_array : hex -> Array<Float>
#
# Dibuang dari versi lama (tidak dipakai skema CKKS):
#   * cosine_similarity  -> skor dihitung oleh matcher CKKS
#   * permutation_key    -> kunci permutasi skema lama
#   * encrypt_vector     -> permutasi vektor skema lama
class FaceRecognitionService
  def self.extract_face(base64_image)
    temp_path = nil

    image_data = base64_image.sub(%r{^data:image/(png|jpg|jpeg);base64,}, "")
    decoded    = Base64.decode64(image_data)

    temp_path = Rails.root.join("tmp", "scan_#{SecureRandom.hex(8)}.jpg").to_s
    File.binwrite(temp_path, decoded)

    cpp = Rails.root.join("lib", "engine", "face_engine").to_s
    # Argumen dikirim terpisah (bukan interpolasi string) -> aman dari spasi/injeksi.
    stdout, _stderr, status = Open3.capture3(cpp, temp_path)

    if status.success? && stdout.include?("SUCCESS:")
      { success: true, embedding: stdout.split("SUCCESS:")[1].strip }
    else
      msg = stdout.include?("ERROR:") ? stdout.split("ERROR:")[1].strip : "Kegagalan sistem AI"
      { success: false, error: msg }
    end
  ensure
    # PRIVASI: foto mentah SELALU dihapus (sukses maupun gagal).
    File.delete(temp_path) if temp_path && File.exist?(temp_path)
  end

  def self.hex_to_float_array(hex_str)
    # pack('H*')  : hex -> byte
    # unpack('e*'): byte -> float32 little-endian (cocok dgn output C++ x86/ARM)
    [hex_str].pack("H*").unpack("e*")
  end
end