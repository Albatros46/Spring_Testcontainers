package io.github.albatros46.loans;

import io.github.albatros46.loans.repository.BookRepository;
import io.github.albatros46.loans.repository.LoanRepository;
import io.restassured.http.ContentType;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.context.annotation.Import;
import java.util.ArrayList;
import java.util.List;
import java.util.Map;
import java.util.concurrent.Callable;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import static io.restassured.RestAssured.given;
import static org.assertj.core.api.Assertions.assertThat;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Import(PostgresTestConfiguration.class)
public class LendingConcurrencyTest {

    @Value("${local.server.port}")
    int port;

    @Autowired
    BookRepository books;

    @Autowired
    LoanRepository loans;

    @BeforeEach
    void cleanUp() {
        loans.deleteAllInBatch();
        books.deleteAllInBatch();
    }

    @Test
    void tenThreadsLendingTheSameBookGetExactlyOneSuccess() throws Exception {
        int bookId = given().port(port).contentType(ContentType.JSON).body("{\"isbn\":\"978-0132350884\",\"title\":\"Clean Code\",\"author\":\"Robert C. Martin\"}")
                .when().post("/books").then().statusCode(201).extract().path("id");

        ExecutorService pool = Executors.newFixedThreadPool(10);
        CountDownLatch startGate = new CountDownLatch(1);
        List<Future<Integer>> futures = new ArrayList<>();

        for (int i = 0; i < 10; i++) {
            final int copyOfI = i;
            futures.add(pool.submit((Callable<Integer>) () -> {
                startGate.await();
                return given().port(port).contentType(ContentType.JSON).body(Map.of("memberEmail", "reader" + copyOfI + "@example.com"))
                        .when().post("/books/" + bookId + "/loans").statusCode();
            }));
        }

        startGate.countDown();

        List<Integer> codes = new ArrayList<>();
        for (Future<Integer> future : futures) {
            codes.add(future.get());
        }
        pool.shutdown();

        assertThat(codes).hasSize(10);
        assertThat(codes.stream().filter(c -> c == 201).count()).isEqualTo(1);
        assertThat(codes.stream().filter(c -> c == 409).count()).isEqualTo(9);

        assertThat(loans.findAll().stream().filter(l -> l.getReturnedAt() == null).count()).isEqualTo(1);
    }
}
