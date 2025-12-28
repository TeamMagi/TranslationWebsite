from django.contrib import admin
from django.urls import path, include  # <-- 'include' eklemeyi unutma!

urlpatterns = [
    path('admin/', admin.site.urls),
    
    # Buraya gelen her şeyi 'translator' uygulamasına yolla
    path('', include('translator.urls')),
]