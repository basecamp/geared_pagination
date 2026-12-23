Rails.application.routes.draw do
  resources :recordings do
    get :unpaged, on: :collection
    get :ordered, on: :collection
  end
end
