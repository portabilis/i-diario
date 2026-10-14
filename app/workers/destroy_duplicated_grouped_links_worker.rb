class DestroyDuplicatedGroupedLinksWorker
  include Sidekiq::Worker

  sidekiq_options lock: :until_and_while_executing,
                  queue: :low,
                  on_conflict: { client: :log, server: :reject }

  def perform(entity_id)
    Entity.find(entity_id).using_connection do
      DestroyDuplicatedGroupedLinkService.call
    end
  end
end
