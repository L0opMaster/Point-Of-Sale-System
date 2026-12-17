package com.kaknnea.pos.config;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.List;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.springframework.boot.autoconfigure.web.ServerProperties;
import org.springframework.boot.context.properties.bind.Bindable;
import org.springframework.boot.context.properties.bind.Binder;
import org.springframework.boot.context.properties.source.ConfigurationPropertySources;
import org.springframework.boot.context.properties.source.MapConfigurationPropertySource;
import org.springframework.boot.env.YamlPropertySourceLoader;
import org.springframework.core.env.PropertySource;
import org.springframework.core.io.ClassPathResource;
import org.springframework.util.StreamUtils;
import org.springframework.util.unit.DataSize;

/**
 * The JWT carries every permission of the user as a claim, so a request header is far larger than Tomcat's 8KB default
 * ("Request header is too large", a 400 on every call). Spring Boot 3.x ignores {@code server.max-http-header-size} (an
 * error-level deprecation: no binding, no warning), so the limit must be set with {@code server.max-http-request-header-size}.
 * This binds the real application.yml the way Boot does and fails if the limit is not actually picked up.
 */
class ServerHeaderSizeConfigTest {

    @Test
    void applicationYmlRaisesTheRequestHeaderLimitTo64Kb() throws IOException {
        List<PropertySource<?>> sources = new YamlPropertySourceLoader().load("application", new ClassPathResource("application.yml"));
        Binder binder = new Binder(ConfigurationPropertySources.from(sources));

        ServerProperties server = binder.bind("server", Bindable.of(ServerProperties.class)).get();

        assertEquals(DataSize.ofKilobytes(64), server.getMaxHttpRequestHeaderSize());
    }

    @Test
    void theOldPropertyNameReallyChangesNothing() {
        Binder binder = new Binder(new MapConfigurationPropertySource(Map.of("server.max-http-header-size", "65536")));

        ServerProperties server = binder.bindOrCreate("server", Bindable.of(ServerProperties.class));

        assertEquals(DataSize.ofKilobytes(8), server.getMaxHttpRequestHeaderSize(), "the old key is not bound: the default stays");
    }

    @Test
    void theIgnoredPreBoot3PropertyIsNotUsed() throws IOException {
        String yml = StreamUtils.copyToString(new ClassPathResource("application.yml").getInputStream(), StandardCharsets.UTF_8);

        assertFalse(yml.lines().anyMatch(line -> line.trim().startsWith("max-http-header-size")),
                "server.max-http-header-size is silently ignored by Spring Boot 3.x - use max-http-request-header-size");
    }
}
