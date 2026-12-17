package com.kaknnea.pos.security;

import lombok.Data;
import org.springframework.boot.context.properties.ConfigurationProperties;
import org.springframework.stereotype.Component;

@Data
@Component
@ConfigurationProperties(prefix = "app.rate-limit")
public class RateLimitProperties {
    private boolean enabled = true;
    private boolean trustProxyHeaders = false;
    private int authPerMinute = 15;
    private int qrReadPerMinute = 120;
    private int qrWritePerMinute = 20;
    private int reportsPerMinute = 30;
    private int apiPerMinute = 300;
}
