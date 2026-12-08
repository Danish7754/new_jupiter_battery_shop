class CreateOtpVerifications < ActiveRecord::Migration[8.1]
  def change
    create_table :otp_verifications do |t|
      t.string :phone, null: false
      t.string :otp_digest, null: false

      t.datetime :expires_at, null: false
      t.datetime :verified_at
      t.datetime :consumed_at

      t.integer :attempts, default: 0

      t.timestamps
    end

    add_index :otp_verifications, :phone
  end
end
