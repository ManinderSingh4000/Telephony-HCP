defmodule MyApp.Repo.Migrations.CreateFunWithFlagsTable do
  use Ecto.Migration

  def up do
    FunWithFlags.Store.Persistent.Ecto.create_table()
  end

  def down do
    FunWithFlags.Store.Persistent.Ecto.drop_table()
  end
end
