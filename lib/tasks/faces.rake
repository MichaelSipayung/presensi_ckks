# lib/tasks/faces.rake
# Seeder uji-beban: mengisi N pengguna sintetis yang KONSISTEN dengan hasil
# registrasi nyata (face_ciphertext + face_sketch dari biner ckks_match).
#
# Pakai:
#   # dari embedding LFW (disarankan, berbasis dataset):
#   bin/rails "faces:seed[5000,/home/hannah/attendance_hom/lfw_gallery.csv]"
#   # atau embedding acak (tanpa argumen CSV):
#   bin/rails "faces:seed[5000]"
#   # bersihkan hasil seed:
#   bin/rails faces:clear
namespace :faces do
  desc "Seed N pengguna sintetis (opsional dari CSV embedding 128-kolom)"
  task :seed, [:n, :csv] => :environment do |_t, args|
    require "open3"; require "json"; require "base64"; require "securerandom"

    n    = (args[:n] || 1000).to_i
    csv  = args[:csv]
    bin  = HomomorphicMatchingService::BIN
    keys = HomomorphicMatchingService::KEYS_DIR

    # ---- 1. siapkan N embedding ternormalisasi ----
    emb = []
    if csv && File.exist?(csv)
      File.foreach(csv) do |line|
        v = line.strip.split(",").first(128).map(&:to_f)
        next if v.size < 128
        nn = Math.sqrt(v.sum { |x| x * x }); v = v.map { |x| x / nn } if nn > 0
        emb << v
        break if emb.size >= n
      end
    end
    while emb.size < n
      v = Array.new(128) { rand - 0.5 }; nn = Math.sqrt(v.sum { |x| x * x })
      emb << v.map { |x| x / nn }
    end

    pw  = Devise::Encryptor.digest(User, "password123") # satu hash dipakai bersama (uji)
    now = Time.current
    total_before = User.count

    # ---- 2. proses per-potongan (hemat RAM): enroll batch -> insert_all ----
    emb.each_slice(1000).with_index do |chunk, ci|
      stdin = chunk.map { |e| e.map { |x| format("%.6f", x) }.join(",") }.join("\n")
      so, se, st = Open3.capture3(bin, "enroll", "--keys", keys, stdin_data: stdin)
      abort "enroll gagal: #{se}" unless st.success?
      rows = so.each_line.map { |l| JSON.parse(l) }

      records = rows.map do |j|
        tag = SecureRandom.hex(4)
        { email: "seed_#{tag}@example.com", encrypted_password: pw,
          name: "Seed #{tag}",
          face_ciphertext: Base64.decode64(j["ciphertext_b64"]),
          face_sketch:     Base64.decode64(j["sketch_b64"]),
          enrolled_at: now, created_at: now, updated_at: now }
      end
      User.insert_all(records) unless records.empty?
      puts "  potongan #{ci + 1}: +#{records.size} (total #{User.count})"
    end

    puts "Selesai. Ditambahkan #{User.count - total_before} pengguna. " \
         "Galeri = #{User.where.not(face_ciphertext: nil).count}"
  end

  desc "Hapus pengguna hasil seed (email seed_*)"
  task clear: :environment do
    n = User.where("email LIKE 'seed_%@example.com'").delete_all
    puts "Dihapus #{n} pengguna seed."
  end
end
 