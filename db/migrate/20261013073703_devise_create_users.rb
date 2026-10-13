# frozen_string_literal: true
class DeviseCreateUsers < ActiveRecord::Migration[8.1]
  def change
    create_table :users do |t|
      ## Database authenticatable (login email+password)
      t.string :email,              null: false, default: ""
      t.string :encrypted_password, null: false, default: ""

      ## Rememberable (opsional: "ingat saya")
      t.datetime :remember_created_at

      ## --- Khusus aplikasi presensi (biometrik HE) ---
      t.string   :name, null: false, default: ""  # nama karyawan
      t.binary   :face_ciphertext                   # Enc(x̂) CKKS, ~230 KiB
      t.binary   :face_sketch                       # sketch prefilter (opsional)
      t.datetime :enrolled_at                       # waktu perekaman wajah

      t.timestamps null: false
    end

    add_index :users, :email, unique: true
  end
end