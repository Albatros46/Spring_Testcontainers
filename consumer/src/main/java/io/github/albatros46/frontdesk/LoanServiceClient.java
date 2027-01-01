package io.github.albatros46.frontdesk;

import com.fasterxml.jackson.core.JsonProcessingException;
import com.fasterxml.jackson.core.type.TypeReference;
import com.fasterxml.jackson.databind.DeserializationFeature;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.fasterxml.jackson.databind.SerializationFeature;
import com.fasterxml.jackson.databind.json.JsonMapper;
import com.fasterxml.jackson.datatype.jsr310.JavaTimeModule;

import java.io.IOException;
import java.net.URI;
import java.net.URLEncoder;
import java.net.http.HttpClient;
import java.net.http.HttpRequest;
import java.net.http.HttpResponse;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.util.List;
import java.util.Map;
import java.util.Objects;

/**
 * Client for the Loan Service API.
 */
public final class LoanServiceClient {
    private static final ObjectMapper MAPPER = JsonMapper.builder()
            .addModule(new JavaTimeModule())
            .disable(SerializationFeature.WRITE_DATES_AS_TIMESTAMPS)
            .disable(DeserializationFeature.FAIL_ON_UNKNOWN_PROPERTIES)
            .build();
    private static final Duration REQUEST_TIMEOUT = Duration.ofSeconds(10);

    private final HttpClient httpClient;
    private final String baseUrl;

    /**
     * Constructs a new client with the given base URL.
     * @param baseUrl the base URL of the loan service
     */
    public LoanServiceClient(URI baseUrl) {
        this(baseUrl, HttpClient.newBuilder().connectTimeout(Duration.ofSeconds(5)).build());
    }

    /**
     * Constructs a new client with the given base URL and HttpClient.
     * @param baseUrl the base URL of the loan service
     * @param httpClient the HttpClient to use
     */
    public LoanServiceClient(URI baseUrl, HttpClient httpClient) {
        String s = baseUrl.toString();
        while (s.endsWith("/")) s = s.substring(0, s.length() - 1);
        this.baseUrl = s;
        this.httpClient = httpClient;
    }

    /**
     * Finds a book by ID.
     * @param id the book ID
     * @return the book
     * @throws BookNotFound if not found
     * @throws LoanServiceException on transport or server error
     */
    public Book findBook(long id) {
        String url = baseUrl + "/books/" + id;
        HttpRequest request = HttpRequest.newBuilder()
                .uri(URI.create(url))
                .GET()
                .header("Accept", "application/json")
                .timeout(REQUEST_TIMEOUT)
                .build();
        HttpResponse<String> response = sendRequest(request);
        int status = response.statusCode();
        if (status == 200) {
            return readJson(response.body(), new TypeReference<Book>() {});
        } else if (status == 404) {
            throw new BookNotFound(parseErrorDetail(response.body(), status));
        } else {
            throw unexpectedStatus(response);
        }
    }

    /**
     * Searches for books by query.
     * @param query the search query
     * @return the list of matching books
     * @throws LoanServiceException on error
     */
    public List<Book> searchBooks(String query) {
        Objects.requireNonNull(query, "query");
        String encoded = URLEncoder.encode(query, StandardCharsets.UTF_8);
        String url = baseUrl + "/books?query=" + encoded;
        HttpRequest request = HttpRequest.newBuilder()
                .uri(URI.create(url))
                .GET()
                .header("Accept", "application/json")
                .timeout(REQUEST_TIMEOUT)
                .build();
        HttpResponse<String> response = sendRequest(request);
        int status = response.statusCode();
        if (status == 200) {
            return readJson(response.body(), new TypeReference<List<Book>>() {});
        } else {
            throw unexpectedStatus(response);
        }
    }

    /**
     * Lends a book to a member.
     * @param bookId book ID
     * @param memberEmail member's email
     * @return the loan
     * @throws BookNotFound if the book is not found
     * @throws AlreadyLent if the book is already lent
     * @throws LoanServiceException on other errors
     */
    public Loan lend(long bookId, String memberEmail) {
        Objects.requireNonNull(memberEmail, "memberEmail");
        String url = baseUrl + "/books/" + bookId + "/loans";
        Map<String, String> payload = Map.of("memberEmail", memberEmail);
        String body;
        try {
            body = MAPPER.writeValueAsString(payload);
        } catch (JsonProcessingException e) {
            throw new LoanServiceException("Failed to serialize lend payload", e);
        }
        HttpRequest request = HttpRequest.newBuilder()
                .uri(URI.create(url))
                .POST(HttpRequest.BodyPublishers.ofString(body))
                .header("Accept", "application/json")
                .header("Content-Type", "application/json")
                .timeout(REQUEST_TIMEOUT)
                .build();
        HttpResponse<String> response = sendRequest(request);
        int status = response.statusCode();
        if (status == 201) {
            return readJson(response.body(), new TypeReference<Loan>() {});
        } else if (status == 404) {
            throw new BookNotFound(parseErrorDetail(response.body(), status));
        } else if (status == 409) {
            throw new AlreadyLent(parseErrorDetail(response.body(), status));
        } else {
            throw unexpectedStatus(response);
        }
    }

    private HttpResponse<String> sendRequest(HttpRequest request) {
        try {
            return httpClient.send(request, HttpResponse.BodyHandlers.ofString());
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new LoanServiceException("Request interrupted", e);
        } catch (IOException e) {
            throw new LoanServiceException("Request failed", e);
        }
    }

    private static String parseErrorDetail(String body, int statusCode) {
        if (body == null || body.isBlank()) return "HTTP " + statusCode;
        try {
            var node = MAPPER.readTree(body);
            var detail = node.path("detail");
            if (detail.isTextual() && !detail.asText().isBlank()) {
                return detail.asText();
            }
            var title = node.path("title");
            if (title.isTextual() && !title.asText().isBlank()) {
                return title.asText();
            }
            return "HTTP " + statusCode;
        } catch (JsonProcessingException e) {
            return "HTTP " + statusCode;
        }
    }

    private static LoanServiceException unexpectedStatus(HttpResponse<String> response) {
        return new LoanServiceException("Unexpected status: " + response.statusCode() + " - " + parseErrorDetail(response.body(), response.statusCode()));
    }

    private static <T> T readJson(String body, TypeReference<T> typeRef) {
        T value;
        try {
            value = MAPPER.readValue(body, typeRef);
        } catch (JsonProcessingException e) {
            throw new LoanServiceException("Failed to parse response", e);
        }
        if (value == null) {
            throw new LoanServiceException("Empty response body");
        }
        return value;
    }
}
