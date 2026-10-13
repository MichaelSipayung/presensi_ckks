# app/controllers/users/registrations_controller.rb
class Users::RegistrationsController < Devise::RegistrationsController
  before_action :configure_sign_up_params, only: [:create]

  def create
    build_resource(sign_up_params.except(:face_image))

    return reject("Foto wajah wajib diambil.") if params[:user][:face_image].blank?

    result = FaceRecognitionService.extract_face(params[:user][:face_image])
    return reject("Validasi wajah gagal: #{result[:error]}") unless result[:success]

    emb = FaceRecognitionService.hex_to_float_array(result[:embedding])

    # dup, dscore = HomomorphicMatchingService.search(emb, prefilter: false)  # dedup full scan
    # v2
    dup, dscore = HomomorphicMatchingService.search(emb, k: HomomorphicMatchingService::DEDUP_K)
    if dup && dscore >= FaceMatching::TAU
      return reject("Registrasi ditolak! Wajah sudah terdaftar atas nama '#{dup.name}'.")
    end

    enrolled = HomomorphicMatchingService.enroll(emb)
    resource.face_ciphertext = enrolled[:ciphertext]
    resource.face_sketch     = enrolled[:sketch]
    resource.enrolled_at     = Time.current

    resource.save
    yield resource if block_given?

    if resource.persisted?
      if resource.active_for_authentication?
        set_flash_message! :notice, :signed_up
        sign_up(resource_name, resource)
        respond_with resource, location: after_sign_up_path_for(resource)
      else
        set_flash_message! :notice, :"signed_up_but_#{resource.inactive_message}"
        expire_data_after_sign_in!
        respond_with resource, location: after_inactive_sign_up_path_for(resource)
      end
    else
      render_invalid
    end
  end

  protected
  def configure_sign_up_params
    devise_parameter_sanitizer.permit(:sign_up, keys: [:name, :face_image])
  end

  private
  def reject(msg)
    resource.errors.add(:base, msg); render_invalid
  end
  def render_invalid
    clean_up_passwords resource
    set_minimum_password_length
    render :new, status: :unprocessable_entity
  end
end