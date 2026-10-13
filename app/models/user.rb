# app/models/user.rb
class User < ApplicationRecord
  devise :database_authenticatable, :registerable, :rememberable, :validatable

  has_many :attendances, dependent: :destroy

  attr_accessor :face_image   # foto base64 dari kamera; TIDAK disimpan ke DB
  validates :name, presence: true
end