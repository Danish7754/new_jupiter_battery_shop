module Addresses
  class SetDefaultService
    def initialize(user:, address_id:)
      @user = user
      @address_id = address_id
    end

    def call
      @user.with_lock do
        address = @user.addresses.find(@address_id)

        @user.addresses
             .where(is_default: true)
             .where.not(id: address.id)
             .update_all(
               is_default: false,
               updated_at: Time.current
             )

        address.update!(is_default: true)

        address
      end
    end
  end
end
