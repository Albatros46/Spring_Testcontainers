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
import static io.restassured.RestAssured.given;
import static org.hamcrest.Matchers.containsString;
import static org.hamcrest.Matchers.equalTo;
import static org.hamcrest.Matchers.hasItem;
import static org.hamcrest.Matchers.notNullValue;
import static org.hamcrest.Matchers.nullValue;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
@Import(PostgresTestConfiguration.class)
class BooksApiTest {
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
    void createLendAndReturnHappyPath() {
        var bookId = given().port(port).contentType(ContentType.JSON).body("{\"isbn\":\"978-0132350884\",\"title\":\"Clean Code\",\"author\":\"Robert C. Martin\"}").when().post("/books").then().statusCode(201).body("title", equalTo("Clean Code")).body("isbn", equalTo("978-0132350884")).extract().path("id");

        var loanId = given().port(port).contentType(ContentType.JSON).body("{\"memberEmail\":\"reader1@example.com\"}").when().post("/books/" + bookId + "/loans").then().statusCode(201).body("memberEmail", equalTo("reader1@example.com")).body("returnedAt", nullValue()).extract().path("id");

        given().port(port).when().post("/loans/" + loanId + "/return").then().statusCode(200).body("returnedAt", notNullValue());
    }

    @Test
    void validationErrorNamesTheField() {
        given().port(port).contentType(ContentType.JSON).body("{\"isbn\":\"\",\"title\":\"X\",\"author\":\"Y\"}").when().post("/books").then().statusCode(400).body("title", equalTo("Validation failed")).body("errors.field", hasItem("isbn"));
    }

    @Test
    void unknownBookIsNotFound() {
        given().port(port).when().get("/books/999999").then().statusCode(404).body("status", equalTo(404)).body("detail", containsString("not found"));
    }

    @Test
    void secondOpenLoanIsConflict() {
        var bookId = given().port(port).contentType(ContentType.JSON).body("{\"isbn\":\"978-0135957059\",\"title\":\"Effective Java\",\"author\":\"Joshua Bloch\"}").when().post("/books").then().statusCode(201).extract().path("id");

        given().port(port).contentType(ContentType.JSON).body("{\"memberEmail\":\"reader1@example.com\"}").when().post("/books/" + bookId + "/loans").then().statusCode(201);

        given().port(port).contentType(ContentType.JSON).body("{\"memberEmail\":\"reader2@example.com\"}").when().post("/books/" + bookId + "/loans").then().statusCode(409).body("status", equalTo(409)).body("detail", containsString("already lent"));
    }

    @Test
    void duplicateIsbnIsConflict() {
        given().port(port).contentType(ContentType.JSON).body("{\"isbn\":\"978-0201633610\",\"title\":\"Design Patterns\",\"author\":\"Erich Gamma\"}").when().post("/books").then().statusCode(201);

        given().port(port).contentType(ContentType.JSON).body("{\"isbn\":\"978-0201633610\",\"title\":\"Design Patterns\",\"author\":\"Erich Gamma\"}").when().post("/books").then().statusCode(409).body("detail", containsString("already exists"));
    }

    @Test
    void searchIsCaseInsensitive() {
        given().port(port).contentType(ContentType.JSON).body("{\"isbn\":\"978-0132350884\",\"title\":\"Clean Code\",\"author\":\"Robert C. Martin\"}").when().post("/books").then().statusCode(201);

        given().port(port).queryParam("query", "CLEAN").when().get("/books").then().statusCode(200).body("size()", equalTo(1)).body("[0].title", equalTo("Clean Code"));
    }

    @Test
    void returningTwiceIsConflict() {
        var bookId = given().port(port).contentType(ContentType.JSON).body("{\"isbn\":\"978-0132350884\",\"title\":\"Clean Code\",\"author\":\"Robert C. Martin\"}").when().post("/books").then().statusCode(201).extract().path("id");

        var loanId = given().port(port).contentType(ContentType.JSON).body("{\"memberEmail\":\"reader1@example.com\"}").when().post("/books/" + bookId + "/loans").then().statusCode(201).extract().path("id");

        given().port(port).when().post("/loans/" + loanId + "/return").then().statusCode(200);

        given().port(port).when().post("/loans/" + loanId + "/return").then().statusCode(409).body("detail", containsString("already been returned"));
    }
}
