from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    supabase_url: str
    supabase_service_key: str
    supabase_bucket: str = "product-images"
    # Path to the Firebase service account JSON (Project settings → Service
    # accounts → Generate new private key). Unset: no phone push.
    fcm_service_account_file: str | None = None

    model_config = SettingsConfigDict(env_file=".env")


settings = Settings()