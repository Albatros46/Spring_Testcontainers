package io.github.albatros46.loans.contract;

import au.com.dius.pact.provider.junitsupport.loader.PactFolder;
import au.com.dius.pact.provider.junitsupport.State;
import au.com.dius.pact.provider.junitsupport.Provider;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Tag;
import org.junit.jupiter.api.condition.DisabledIfSystemProperty;
import org.junit.jupiter.api.TestTemplate;
import org.junit.jupiter.api.extension.ExtendWith;
import org.springframework.beans.factory.annotation.Autowired;
import io.github.albatros46.loans.PostgresTestConfiguration;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.jdbc.core.JdbcTemplate;

import au.com.dius.pact.provider.junit5.HttpTestTarget;
import au.com.dius.pact.provider.junit5.PactVerificationContext;
import au.com.dius.pact.provider.spring.junit5.PactVerificationSpringProvider;

// Reads consumer/target/pacts, which exists only after the consumer build: excluded from a plain verify,
// run it with -Dpact.folder.excluded= after 'mvnw -f consumer/pom.xml verify'. CI verifies through the broker.
@Tag("pact-folder")
@DisabledIfSystemProperty(named = "pactbroker.url", matches = ".+")
@Provider("loan-service")
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Import(PostgresTestConfiguration.class)

@PactFolder("consumer/target/pacts")
public class LoanServiceContractTest {

    @LocalServerPort
    int port;

    @Autowired
    JdbcTemplate jdbcTemplate;

    @BeforeEach
    void before(PactVerificationContext context) {
        context.setTarget(new HttpTestTarget("localhost", port));
    }

    @TestTemplate
    @ExtendWith(PactVerificationSpringProvider.class)
    void pactVerificationTestTemplate(PactVerificationContext context) {
        context.verifyInteraction();
    }

    private void resetData() {
        jdbcTemplate.execute("TRUNCATE TABLE loan, book RESTART IDENTITY CASCADE");
    }

    @State("a book with id 1 exists")
    void bookExists() {
        resetData();
        jdbcTemplate.execute("INSERT INTO book (id, isbn, title, author) VALUES (1, '978-0-00-000000-1', 'Example Title', 'Alex Tester')");
    }

    @State("no book with id 999 exists")
    void noBookWithId999() {
        resetData();
    }

    @State("books by Alex Tester exist")
    void booksByAlexTesterExist() {
        bookExists();
    }

    @State("a book with id 1 exists and is not lent")
    void bookNotLent() {
        bookExists();
    }

    @State("a book with id 1 is already lent")
    void bookAlreadyLent() {
        bookNotLent();
        jdbcTemplate.execute("INSERT INTO loan (book_id, member_email, lent_at, returned_at) VALUES (1, 'someone@example.com', now(), NULL)");
    }
}
