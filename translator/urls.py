from django.urls import path
from . import views

urlpatterns = [
    # Ana sayfa (Çeviri)
    path('', views.translation_page, name='home'),
    
    # Yönetim Sayfası
    path('yonetim/', views.data_management, name='manage'),
]