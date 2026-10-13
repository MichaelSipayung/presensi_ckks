# frozen_string_literal: true
require "open3"
require "json"
require "base64"

# HomomorphicMatchingService (v2 — scalable)
# ==========================================
# Perbedaan dari v1: prefilter sketch dikerjakan DI RUBY, sehingga hanya K
# ciphertext (kandidat teratas) yang ditarik dari DB dan dikirim ke biner.
# Di galeri ribuan ini jauh lebih hemat RAM/IO daripada menarik semua ciphertext.
#
#   search(embedding, k:) -> [user_or_nil, best_score]
#     1. hitung sketch probe (konvensi identik biner C++),
#     2. tarik HANYA (id, face_sketch) semua pengguna (32 byte/orang),
#     3. peringkat Hamming -> ambil top-k id,
#     4. tarik ciphertext hanya untuk k id itu -> biner HE (PREFILTER:0).
module HomomorphicMatchingService
  BIN      = ENV.fetch("CKKS_MATCH_BIN", Rails.root.join("bin", "ckks_match").to_s)
  KEYS_DIR = ENV.fetch("CKKS_KEYS_DIR",  Rails.root.join("storage", "ckks_keys").to_s)
  K        = (ENV["ATTENDANCE_K"] || 200).to_i    # kandidat utk presensi
  DEDUP_K  = (ENV["DEDUP_K"]      || 2000).to_i    # kandidat utk dedup registrasi

  POP = (0..255).map { |i| i.to_s(2).count("1") }.freeze

  module_function

  def l2_normalize(vec)
    n = Math.sqrt(vec.sum { |x| x * x })
    n.zero? ? vec : vec.map { |x| x / n }
  end

  # Matriks proyeksi sketch (dibaca sekali per proses).
  def sketch_proj
    @sketch_proj ||= begin
      raw = File.binread(File.join(KEYS_DIR, "sketch_proj.bin"))
      bits, dim = raw[0, 8].unpack("l<2")
      { bits: bits, dim: dim, r: raw[8, bits * dim * 8].unpack("E*") }
    end
  end

  # Sketch probe: samakan dgn biner (nilai di-%.6f dulu, bit LSB-first).
  def probe_sketch(embedding)
    sp = sketch_proj
    x  = l2_normalize(embedding).map { |v| format("%.6f", v).to_f }
    bytes = Array.new(sp[:bits] / 8, 0)
    r = sp[:r]; dim = sp[:dim]
    sp[:bits].times do |b|
      base = b * dim; dot = 0.0
      dim.times { |d| dot += r[base + d] * x[d] }
      bytes[b / 8] |= (1 << (b % 8)) if dot >= 0
    end
    bytes.pack("C*")
  end

  def hamming(a, b)
    d = 0; n = [a.bytesize, b.bytesize].min
    n.times { |i| d += POP[a.getbyte(i) ^ b.getbyte(i)] }
    d
  end

  def enroll(embedding)
    csv = l2_normalize(embedding).map { |x| format("%.6f", x) }.join(",")
    j = JSON.parse(run_lines("enroll", csv).first)
    { ciphertext: Base64.decode64(j["ciphertext_b64"]),
      sketch:     Base64.decode64(j["sketch_b64"]) }
  end

  def search(embedding, k: K)
    t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    psk = probe_sketch(embedding)

    sketches = User.where.not(face_ciphertext: nil).pluck(:id, :face_sketch)
    return [nil, 0.0] if sketches.empty?

    ranked   = sketches.sort_by { |_id, sk| sk ? hamming(psk, sk) : (sketch_proj[:bits] + 1) }
    cand_ids = ranked.first([k, ranked.size].min).map(&:first)
    cts      = User.where(id: cand_ids).pluck(:id, :face_ciphertext)

    probe = l2_normalize(embedding).map { |x| format("%.6f", x) }.join(",")
    lines = ["PROBE:#{probe}", "PREFILTER:0", "K:#{cts.size}"]
    cts.each { |id, ct| lines << "#{id},#{Base64.strict_encode64(ct)}," }

    out = JSON.parse(run_lines("search", lines.join("\n"), json: true).first)
    bid = out["best_id"].to_i
    bid = nil if bid < 0

    ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0) * 1000).round
    Rails.logger.info("[HE search] galeri=#{sketches.size} kandidat=#{cts.size} best=#{bid} skor=#{out['best_score']} #{ms} ms")
    [bid && User.find_by(id: bid), out["best_score"].to_f]
  end

  def run_lines(sub, stdin, json: false)
    args = [BIN, sub, "--keys", KEYS_DIR]
    args += ["--format", "json"] if json
    so, se, st = Open3.capture3(*args, stdin_data: stdin)
    raise "ckks_match #{sub} gagal: #{se}" unless st.success?
    so.each_line.map(&:strip).reject(&:empty?)
  end
end