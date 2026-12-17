package com.kaknnea.pos.config;

import com.kaknnea.pos.security.AuditLogInterceptor;
import com.kaknnea.pos.security.FeatureModuleInterceptor;
import com.kaknnea.pos.service.MediaStorageService;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.servlet.config.annotation.InterceptorRegistry;
import org.springframework.web.servlet.config.annotation.ResourceHandlerRegistry;
import org.springframework.web.servlet.config.annotation.WebMvcConfigurer;

@Configuration
public class WebMvcConfig implements WebMvcConfigurer {
    private final MediaStorageService mediaStorageService;
    @Autowired(required = false)
    private FeatureModuleInterceptor featureModuleInterceptor;
    @Autowired(required = false)
    private AuditLogInterceptor auditLogInterceptor;

    public WebMvcConfig(MediaStorageService mediaStorageService) {
        this.mediaStorageService = mediaStorageService;
    }

    @Override
    public void addInterceptors(InterceptorRegistry registry) {
        if (featureModuleInterceptor != null) {
            registry.addInterceptor(featureModuleInterceptor).addPathPatterns("/api/**");
        }
        if (auditLogInterceptor != null) {
            registry.addInterceptor(auditLogInterceptor).addPathPatterns("/api/**");
        }
    }

    @Override
    public void addResourceHandlers(ResourceHandlerRegistry registry) {
        registry.addResourceHandler("/media/**")
                .addResourceLocations(mediaStorageService.getUploadRoot().toUri().toString() + "/");
    }
}
