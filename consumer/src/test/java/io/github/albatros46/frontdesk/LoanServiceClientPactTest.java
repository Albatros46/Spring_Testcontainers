package io.github.albatros46.frontdesk;

import au.com.dius.pact.consumer.junit5.PactConsumerTestExt;
import au.com.dius.pact.core.model.annotations.Pact;
import au.com.dius.pact.core.model.V4Pact;
import au.com.dius.pact.core.model.PactSpecVersion;
import au.com.dius.pact.consumer.junit5.PactTestFor;
import au.com.dius.pact.consumer.dsl.PactBuilder;
import au.com.dius.pact.consumer.MockServer;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;

import java.net.URI;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertNotNull;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static au.com.dius.pact.consumer.dsl.LambdaDsl.newJsonBody;
import static au.com.dius.pact.consumer.dsl.LambdaDsl.newJsonArrayMinLike;

@ExtendWith(PactConsumerTestExt.class)
public class LoanServiceClientPactTest {

    @Pact(consumer = "front-desk-client", provider = "loan-service")
    public V4Pact bookExists(PactBuilder builder) {
        return builder
            .given("a book with id 1 exists")
            .expectsToReceiveHttpInteraction("get book 1", b -> b
                .withRequest(r -> r
                    .method("GET")
                    .path("/books/1")
                )
                .willRespondWith(r -> r
                    .status(200)
                    .header("Content-Type", "application/json")
                    .body(newJsonBody(o -> {
                        o.numberValue("id", 1);
                        o.stringType("isbn", "978-0-00-000000-1");
                        o.stringType("title", "Example Title");
                        o.stringType("author", "Alex Tester");
                        if (Boolean.getBoolean("pact.break")) {
                            o.stringType("shelfMark", "A-1");
                        }
                    }).build())
                )
            ).toPact();
    }

    @Pact(consumer = "front-desk-client", provider = "loan-service")
    public V4Pact bookNotFound(PactBuilder builder) {
        return builder
            .given("no book with id 999 exists")
            .expectsToReceiveHttpInteraction("get missing book 999", b -> b
                .withRequest(r -> r
                    .method("GET")
                    .path("/books/999")
                )
                .willRespondWith(r -> r
                    .status(404)
                    .header("Content-Type", "application/problem+json")
                    .body(newJsonBody(o -> {
                        o.numberValue("status", 404);
                        o.stringType("title", "Not found");
                        o.stringType("detail", "No book with id 999");
                    }).build())
                )
            ).toPact();
    }

    @Pact(consumer = "front-desk-client", provider = "loan-service")
    public V4Pact booksByTester(PactBuilder builder) {
        return builder
            .given("books by Alex Tester exist")
            .expectsToReceiveHttpInteraction("search books by tester", b -> b
                .withRequest(r -> r
                    .method("GET")
                    .path("/books")
                    .queryParameter("query", "tester")
                )
                .willRespondWith(r -> r
                    .status(200)
                    .header("Content-Type", "application/json")
                    .body(newJsonArrayMinLike(1, arr ->
                        arr.object(o -> {
                            o.numberType("id", 1);
                            o.stringType("isbn", "978-0-00-000000-1");
                            o.stringType("title", "Example Title");
                            o.stringType("author", "Alex Tester");
                        })
                    ).build())
                )
            ).toPact();
    }

    @Pact(consumer = "front-desk-client", provider = "loan-service")
    public V4Pact bookNotLent(PactBuilder builder) {
        return builder
            .given("a book with id 1 exists and is not lent")
            .expectsToReceiveHttpInteraction("lend book 1", b -> b
                .withRequest(r -> r
                    .method("POST")
                    .path("/books/1/loans")
                    .header("Content-Type", "application/json")
                    .body(newJsonBody(o -> o.stringValue("memberEmail", "reader@example.com")).build())
                )
                .willRespondWith(r -> r
                    .status(201)
                    .header("Content-Type", "application/json")
                    .body(newJsonBody(o -> {
                        o.numberType("id", 1);
                        o.numberValue("bookId", 1);
                        o.stringType("memberEmail", "reader@example.com");
                        o.datetime("lentAt", "yyyy-MM-dd'T'HH:mm:ss.SSSSSSXXX");
                    }).build())
                )
            ).toPact();
    }

    @Pact(consumer = "front-desk-client", provider = "loan-service")
    public V4Pact bookAlreadyLent(PactBuilder builder) {
        return builder
            .given("a book with id 1 is already lent")
            .expectsToReceiveHttpInteraction("lend lent book 1", b -> b
                .withRequest(r -> r
                    .method("POST")
                    .path("/books/1/loans")
                    .header("Content-Type", "application/json")
                    .body(newJsonBody(o -> o.stringValue("memberEmail", "reader@example.com")).build())
                )
                .willRespondWith(r -> r
                    .status(409)
                    .header("Content-Type", "application/problem+json")
                    .body(newJsonBody(o -> {
                        o.numberValue("status", 409);
                        o.stringType("title", "Conflict");
                        o.stringType("detail", "Book 1 is already lent");
                    }).build())
                )
            ).toPact();
    }

    @Test
    @PactTestFor(pactMethod = "bookExists", pactVersion = PactSpecVersion.V4)
    void findsBookById(MockServer server) {
        LoanServiceClient client = new LoanServiceClient(URI.create(server.getUrl()));
        Book book = client.findBook(1L);
        assertEquals(new Book(1L, "978-0-00-000000-1", "Example Title", "Alex Tester"), book);
    }

    @Test
    @PactTestFor(pactMethod = "bookNotFound", pactVersion = PactSpecVersion.V4)
    void reportsMissingBook(MockServer server) {
        LoanServiceClient client = new LoanServiceClient(URI.create(server.getUrl()));
        BookNotFound ex = assertThrows(BookNotFound.class, () -> client.findBook(999L));
        assertEquals("No book with id 999", ex.getMessage());
    }

    @Test
    @PactTestFor(pactMethod = "booksByTester", pactVersion = PactSpecVersion.V4)
    void searchesBooksByTester(MockServer server) {
        LoanServiceClient client = new LoanServiceClient(URI.create(server.getUrl()));
        List<Book> books = client.searchBooks("tester");
        assertEquals(List.of(new Book(1L, "978-0-00-000000-1", "Example Title", "Alex Tester")), books);
    }

    @Test
    @PactTestFor(pactMethod = "bookNotLent", pactVersion = PactSpecVersion.V4)
    void lendsAvailableBook(MockServer server) {
        LoanServiceClient client = new LoanServiceClient(URI.create(server.getUrl()));
        Loan loan = client.lend(1L, "reader@example.com");
        assertEquals(1L, loan.bookId());
        assertEquals("reader@example.com", loan.memberEmail());
        assertNotNull(loan.id());
        assertNotNull(loan.lentAt());
        assertNull(loan.returnedAt());
    }

    @Test
    @PactTestFor(pactMethod = "bookAlreadyLent", pactVersion = PactSpecVersion.V4)
    void rejectsLentBook(MockServer server) {
        LoanServiceClient client = new LoanServiceClient(URI.create(server.getUrl()));
        AlreadyLent ex = assertThrows(AlreadyLent.class, () -> client.lend(1L, "reader@example.com"));
        assertEquals("Book 1 is already lent", ex.getMessage());
    }
}
