# config/initializers/face_matching.rb
module FaceMatching
  TAU = (ENV["FACE_TAU"] || 0.60).to_f
  K   = (ENV["ATTENDANCE_K"] || 200).to_i
end